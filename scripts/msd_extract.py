#!/usr/bin/env python3
"""Decrypt a Samsung MuseM (T-MSM*) upgrade.msd and extract its sections.

Verified on 2026-12-04 against T-MSMDEUC-1510.0 (build 2026-07-27) and
T-MSMDEUC-1500.9.

Container format (MSDU11): header + section table, then "Salted__"+salt and an
AES-CBC encrypted descriptor tree (TLV), followed by the sections, each
AES-CBC encrypted with MD5(section.iv) as IV.

Provenance:
- Container/TLV structure: Synacktiv GreHack 2021, `firmware/decrypt.py` from
  github.com/synacktiv/samsung-q60t-exploit (parsed there from offset 0x139).
- AES-128 key `282e70fd55e2ad741c4df96138d62980` ("MuseM", 2019): part of the
  unixtract bundle (`keys.ukf`), documented in
  github.com/Luminger/samsung-tv-usb-root `docs/PROVENANCE.md`.
- An earlier version of this script used a wrong passphrase string and a wrong
  TLV start; both are fixed here. The descriptor tree starts right after the
  banner "Tizen Software Upgrade Tree Binary Format ver. X.Y".

Usage:
    python3 scripts/msd_extract.py <upgrade.msd> <output_dir>
"""
import argparse
import hashlib
import json
import os
import struct
import sys

from Crypto.Cipher import AES

AES_KEY = bytes.fromhex("282e70fd55e2ad741c4df96138d62980")
BANNER = b"Tizen Software Upgrade Tree Binary Format"

# Tag-Laengen (nach dem 4-Byte-Tag), aus dem Referenzparser abgeleitet.
TAGS = {
    0x01: "OUUpgradeItemDesc",
    0x07: "OUDataProcessingDesc",
    0x0A: "OUSWFileVersionDesc/Filename",
    0x0B: "OUSWFileVersionDesc",
    0x0E: "OUAESEncryptionDesc",
    0x10: "OURSAValidationDesc",
    0x12: "OUCRC32ValidationDesc",
    0x13: "OUGroupInfoDesc",
    0x37: "SecureDowngradeDesc",
}


def u32(b, o=0):
    return struct.unpack_from("<I", b, o)[0]


def u64(b, o=0):
    return struct.unpack_from("<Q", b, o)[0]


def parse_header(data):
    if data[:6] != b"MSDU11":
        raise SystemExit("no MSDU11 header")
    off = 6 + 12
    nsec = u32(data, off)
    off += 4
    sections = []
    for _ in range(nsec):
        sid, soff, ssize = struct.unpack_from("<IQQ", data, off)
        off += 20
        sections.append((sid, soff, ssize))
    _, _, _, enc_size = struct.unpack_from("<IIII", data, off)
    off += 16
    model_len = data[off]
    off += 1
    model = data[off:off + model_len].decode("ascii", "replace")
    off += model_len
    sp = data.find(b"Salted__", off, off + 128)
    if sp < 0:
        raise SystemExit("Salted__ marker not found")
    salt = data[sp + 8:sp + 16]
    enc_infos = data[sp + 16:sp + 16 + (enc_size - 24)]
    return model, sections, salt, enc_infos


def decrypt_infos(enc_infos, salt):
    iv = hashlib.md5(salt).digest()
    return AES.new(AES_KEY, AES.MODE_CBC, iv).decrypt(enc_infos)


def walk(blob, start):
    """Walk the descriptor tree from `start`; collect items."""
    items = []
    rb = blob[start:]
    while rb:
        if len(rb) < 4:
            break
        tag = u32(rb, 0)
        if tag not in TAGS:
            break
        rb = rb[4:]
        if tag == 0x01:
            rb = rb[1:]
            items.append({"name": None, "iv": None, "size": 0})
            rb = rb[4 + 1 + 8 + 8 + 5 + 6:]
        elif tag == 0x0A:
            if not items:
                # tree version ("...ver. 1.9"), not a filename: 1 byte + u32 next
                rb = rb[1 + 4:]
                continue
            rb = rb[1:]
            if not rb:
                break
            n = rb[0]
            name = rb[1:1 + n]
            rb = rb[2 + n:]
            rb = rb[4:]
            items[-1]["name"] = name
        elif tag == 0x0E:
            rb = rb[1:]
            n = rb[0]
            iv = rb[1:1 + n]
            rb = rb[1 + n:]
            size = u64(rb, 0)
            rb = rb[8 + 1 + 4:]
            if items:
                items[-1]["iv"] = iv
                items[-1]["size"] = size
        elif tag == 0x0B:
            rb = rb[1 + 4:]
        elif tag == 0x07 or tag == 0x12 or tag == 0x13:
            rb = rb[1 + 5 + 4:]
        elif tag == 0x10:
            rb = rb[1:]
            rb = rb[4:]
            sig = struct.unpack_from("<H", rb, 0)[0]
            rb = rb[2 + sig + 1 + 4:]
        elif tag == 0x37:
            rb = rb[1 + 13 + 4:]
    return items


def main():
    ap = argparse.ArgumentParser("Samsung MuseM upgrade.msd extract")
    ap.add_argument("input")
    ap.add_argument("output_dir")
    ap.add_argument("--manifest", default=None, help="JSON manifest (default: <out>/manifest.json)")
    args = ap.parse_args()

    data = open(args.input, "rb").read()
    model, sections, salt, enc_infos = parse_header(data)
    dec = decrypt_infos(enc_infos, salt)

    pos = dec.find(BANNER)
    if pos < 0:
        raise SystemExit("banner not found — wrong key/format?")
    end = dec.find(b"\x00", pos)
    if end < 0:
        raise SystemExit("banner NUL not found")
    items = walk(dec, end + 1)
    if len(items) < len(sections):
        raise SystemExit(f"parsed only {len(items)} items for {len(sections)} sections")
    print(f"[+] model={model} sections={len(sections)} banner@{pos:#x} tlv@{end + 1:#x}")

    os.makedirs(args.output_dir, exist_ok=True)
    manifest = {"model": model, "sections": []}
    for (sid, soff, ssize), it in zip(sections, items):
        if not it["name"] or not it["iv"]:
            raise SystemExit(f"section {sid} without name/IV")
        sec = data[soff:soff + ssize]
        obj = AES.new(AES_KEY, AES.MODE_CBC, hashlib.md5(it["iv"]).digest())
        out = obj.decrypt(sec)
        name = it["name"].decode("ascii")
        path = os.path.join(args.output_dir, name)
        with open(path, "wb") as f:
            f.write(out)
        sha = hashlib.sha256(out).hexdigest()
        manifest["sections"].append({
            "id": sid, "file": name, "size": len(out),
            "declared_size": it["size"], "sha256": sha,
        })
        print(f"[+] {name:16s} {len(out):#010x}  {sha}")

    mpath = args.manifest or os.path.join(args.output_dir, "manifest.json")
    with open(mpath, "w") as f:
        json.dump(manifest, f, indent=2)
    print(f"[+] manifest: {mpath}")


if __name__ == "__main__":
    main()
