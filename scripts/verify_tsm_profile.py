#!/usr/bin/env python3
"""Verify a kernel/module profile against the published `tv` chain (T-MSM/Muse.M).

Reference profile: github.com/Luminger/samsung-tv-usb-root
`docs/FIRMWARE-COMPATIBILITY.md` (hardware-verified on GQ65Q70R,
T-MSMDEUC-1500.9). For any unpacked MSDU11 image this script answers: are the
kernel addresses, gadgets, cave and exFAT modules identical?

Usage:
    python3 scripts/verify_tsm_profile.py <decrypted_dir> [--rootfs <dir>]

Expects uImage in <decrypted_dir> (platform.img optional).
Exit 0 = all hard checks passed, 1 = mismatch.
"""
import argparse
import hashlib
import os
import struct
import sys

KERNEL_BASE = 0xC0008000
UIMAGE_HDR = 64

# Referenz `tv`-Profil (Luminger docs/FIRMWARE-COMPATIBILITY.md)
PROFILE = {
    "call_usermodehelper": 0xC003A2E4,
    "memcpy": 0xC02014C0,
    "v7_coherent_kern_range": 0xC001CEE8,
    "schedule_timeout_uninterruptible": 0xC051EDCC,
}
GADGETS = {
    # name: (addr, expected bytes)
    "ldm ip,{r2,r3,r4,r7-r10,sp,lr,pc}": (0xC053107C, bytes.fromhex("9ce79ce8")),
    "copy window (mov r2,r4; mov r1,ip; mov r0,r6; blx r3)":
        (0xC010A158, bytes.fromhex("0420a0e10c10a0e10600a0e133ff2fe1")),
    "post-copy r1 saver": (0xC04A4E5C, bytes.fromhex("f021c4e1")),
    "cache-flush wrapper": (0xC0012B94, bytes.fromhex("1c1084e2")),
}
UEP_GATE = 0xC01D49B8
CAVE = (0xC0008358, 0xC0009000)
MODULES = {
    "exfat_core.ko": "a96d482e769f080567bdef5ae1cbe411da1cc7c3477646281ffe5a871e8bcde4",
    "exfat_fs.ko": "a6a21fc58bdb748fc97b810d1aacf42552570059495e42f40de7c38f743c93ab",
}


def ksym(img, name, base=KERNEL_BASE):
    needle = name.encode() + b"\x00"
    hits = []
    off = 0
    while True:
        off = img.find(needle, off)
        if off < 0:
            break
        saddr = base + off
        tgt = struct.pack("<I", saddr)
        p = 0
        while True:
            p = img.find(tgt, p)
            if p < 0 or p < 4:
                break
            if p % 8 in (0, 4):
                val = struct.unpack_from("<I", img, p - 4)[0]
                if 0xC0000000 <= val < 0xF0000000:
                    hits.append(val)
            p += 4
        off += 1
    return sorted(set(hits))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("decrypted_dir")
    ap.add_argument("--rootfs", default=None,
                    help="entpackter VDFS-Rootfs (Default: <dir>/rootfs)")
    args = ap.parse_args()

    ok = True
    ui = os.path.join(args.decrypted_dir, "uImage")
    raw = open(ui, "rb").read()
    magic, _, t, size, load, ep, dcrc, _, arch, typ, comp, nm = struct.unpack(">IIIIIIIBBBB32s", raw[:64])
    print(f"[i] uImage {nm.rstrip(chr(0).encode()).decode()}  build={t}  size={size:#x}  load={load:#x}  comp={comp}")
    if magic != 0x27051956 or comp != 0 or arch != 2:
        print("[!] unexpected uImage header")
        ok = False
    img = raw[UIMAGE_HDR:UIMAGE_HDR + size]

    print("\n== exported symbols (__ksymtab) ==")
    for name, want in PROFILE.items():
        hits = ksym(img, name)
        got = hits[0] if hits else None
        status = "OK " if got == want else "BAD"
        if got != want:
            ok = False
        print(f"  {status} {name:34s} expected {want:#010x}  found {got if got is None else hex(got)}")

    def at(addr, n):
        o = addr - KERNEL_BASE
        return img[o:o + n]

    print("\n== gadgets / code sites ==")
    for name, (addr, want) in GADGETS.items():
        got = at(addr, len(want))
        status = "OK " if got == want else "BAD"
        if got != want:
            ok = False
        print(f"  {status} {name:60s} {addr:#010x}  {got.hex(' ')}")

    print("\n== UEP gate (function prologue, patched by the stage) ==")
    pro = at(UEP_GATE, 16)
    looks_like_prologue = pro[0:4] == bytes.fromhex("0dc0a0e1")  # mov r12, sp
    print(f"  {'OK ' if looks_like_prologue else 'BAD'} {UEP_GATE:#010x}  {pro.hex(' ')}")
    ok &= looks_like_prologue

    print("\n== cave (must be zero in the image) ==")
    a, b = CAVE
    cave = at(a, b - a)
    zero = cave == b"\x00" * len(cave)
    print(f"  {'OK ' if zero else 'BAD'} {a:#010x}..{b:#010x}  {len(cave)} Bytes  zero={zero}")
    ok &= zero

    rootfs = args.rootfs or os.path.join(args.decrypted_dir, "rootfs")
    kdir = None
    for cand in ("root/usr/lib/modules/4.1.10/kernel", "root/lib/modules/4.1.10/kernel"):
        if os.path.isdir(os.path.join(rootfs, cand)):
            kdir = os.path.join(rootfs, cand)
            break
    if kdir:
        print(f"\n== exFAT modules ({kdir}) ==")
        for fn, want in MODULES.items():
            p = os.path.join(kdir, fn)
            if not os.path.isfile(p):
                print(f"  BAD {fn}: missing")
                ok = False
                continue
            got = hashlib.sha256(open(p, "rb").read()).hexdigest()
            status = "OK " if got == want else "BAD"
            if got != want:
                ok = False
            print(f"  {status} {fn:14s} {got}")
    else:
        print("\n[!] no unpacked rootfs found (platform.img not yet unpacked via vdfs-unpack?)")

    print("\n" + ("ERGEBNIS: Profil stimmt ueberein (zero-delta)." if ok
                  else "RESULT: MISMATCH — do not use the stick blindly!"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
