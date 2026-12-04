# AGENTS.md — SammySaysSudo

This repository contains **one** exploit chain: Samsung TV root via USB stick
(crafted exFAT → `num_ext` overflow in Samsung's exFAT driver → cave stage →
UEP patch → signed bash → Dropbear). Your job is to **understand, maintain and
port** that chain to other Samsung TVs — not to hunt for new attack surfaces.

## 0. Hard rules

1. **Own devices only.** No third-party TVs, no serial numbers, keys or logs
   from other people in the repo.
2. **Never flash firmware.** The chain patches RAM only. No writes to eMMC, no
   `dd` onto TV partitions, no update packages.
3. **No guessed addresses.** Every address that goes into an image must be
   derived from the *matching* kernel/module and verified against the image
   (`scripts/verify_tsm_profile.py`, pattern search, read-back).
4. **Writes are expensive.** Read first, then write, then read again. No large
   `mmap`s on codec/DMA nodes — that has already pushed a TV into a watchdog
   reboot loop.
5. **Recovery path first.** Keep the stick at hand: failure = reboot, pull the
   stick = normal boot. No flash risk, but also no "quick try".
6. **Document.** Every new profile ships with an entry in `profiles/` and a row
   in the README status table.

## 1. Layout

| Path | Purpose |
|---|---|
| `builder/` | Upstream toolkit (Luminger, AGPL-3.0). **Already contains** profiles `tv` (T-MSM) and `q800t` (NikeL). |
| `builder/tools/mk_usb_stick.py` | Builds the stick image (p1 trigger + p2 payload). |
| `builder/tools/mk_trigger.py` | Builds the crafted exFAT (p1). |
| `builder/tools/build_cave_blob.py` | Builds the cave control block (register frames). |
| `builder/tools/build_kernel_stage.py` | Builds the kernel stage (UEP patch + bash start). |
| `profiles/*.json` | Addresses + module hashes per platform (human-readable). |
| `scripts/msd_extract.py` | Decrypt `upgrade.msd` (MSDU11, MuseM key). |
| `scripts/verify_tsm_profile.py` | Verify a profile against an unpacked image. |
| `docs/` | Chain, acquisition, porting, examples. |
| `docs/PERSISTENCE.md` + `persist/` | Optional T-MSM persistence (root without the stick). Platform-specific — not a generic entry point. |
| `docs/DEBLOAT.md` + `debloat/` | Post-root cleanup: ad hostname blocking, heavy apps, UI cards. Runtime-only unless hooked at boot. |

## 2. Building

```sh
./build-stick.sh q800t              # default key: ~/.ssh/id_ed25519.pub
./build-stick.sh tv /path/to/key.pub
```

Always check: exit code, image size (~76 MiB), SHA-256, and that all profile
constants are present in the image:

```sh
python3 - <<'EOF'
import struct
d=open('out/q800t.img','rb').read()
for n,v in (("umh",0xC003B87C),("uep",0xC01DE028),("ldm",0xC05455BC)):
    print(n, "OK" if struct.pack("<I",v) in d else "MISSING")
EOF
```

## 3. Porting (short form — details in `docs/PORTING.md`)

1. Acquire firmware (Samsung support page, model → "Upgrade File (USB type)"),
   read `info.txt` (family, version, key type, build date). Details:
   `docs/ACQUISITION.md`.
2. Decrypt: `unixtract` (built-in keys: `MSD11`, `NKL/NKM`, `KSU2EC`, `PTM*`, …)
   — or the included `scripts/msd_extract.py` for MuseM.
3. Unpack `platform.img` (VDFS4) with `vdfs-unpack` → `exfat_*.ko`.
4. Record module version/hash/vermagic; compare against `profiles/`.
5. Extract `uImage` → kernel version + symbols (`__ksymtab`):
   `call_usermodehelper`, `memcpy`, `v7_coherent_kern_range`,
   `schedule_timeout_uninterruptible`, `SfdUepVerifyFileSignature`.
6. Find a cave (zero run ≥ 0x600 in `.text`, ideally `0xC0008358..0xC0009000`).
7. Find gadgets: `ldm ip,{…}`, copy window (`mov r2,r4; mov r1,ip; mov r0,r6;
   blx r3`), `save_r1` (`strd r2,[r4]; str r1,[r4,#0x18]`), flush wrapper
   (`add r1,r4,#0x1c; mov r0,r4; bl <coherent>`).
8. Add the profile in `builder/tools/*.py` **and** document it in `profiles/`.
9. Build the image, then test **incrementally** (hot-plug first, cold boot after).

**Stop criteria:** module hash unknown and geometry not derivable → do not
build. UEP prologue differs → verify the patch, do not guess.

## 4. Testing

```sh
# plug the stick in (hot-plug is enough on T-MSM/NikeL)
nc -z -G2 <TV-IP> 22 && ssh -i ~/.ssh/id_ed25519 root@<TV-IP> 'id; uname -srm'
```

If port 22 stays closed: build the beacon variant
(`--beacon <PC-IP>:4444`) — it gives you a shell independent of mount names.

## 5. Do not

- Do not experiment with `LD_PRELOAD` through shared env files on the TV
  (it reaches dozens of services → boot loop).
- Do not write to unverified physmap addresses.
- Do not change `builder/` behaviour beyond what a profile justifies; keep
  upstream semantics.
- Do not commit firmware, keys, or device dumps.

## 6. License and attribution

This repo is **AGPL-3.0-only** (`LICENSE`). `builder/` is an unmodified copy of
[Luminger/samsung-tv-usb-root](https://github.com/Luminger/samsung-tv-usb-root)
(AGPL-3.0-only) — the chain is their work, not ours. Other upstreams (Synacktiv,
unixtract, vdfs-unpack, Dropbear, musl) are credited in `NOTICE.md`.

When redistributing — source *or* built images — ship `LICENSE`, `NOTICE.md`
and `builder/LICENSE`. Do not remove upstream copyright headers.
