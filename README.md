# SammySaysSudo — Samsung TV USB Root

A toolkit for exactly one thing: rooting Samsung TVs from a **USB stick**. A
crafted exFAT file system triggers the `num_ext` stack overflow in Samsung's
exFAT driver; a cave stage patches the UEP signature check and starts a root
shell. This repository contains the complete chain, ready-made platform
profiles, verification tools, and a step-by-step guide to port it to **other
Samsung TVs**.

> **Your own device only.** The chain writes **nothing** to TV firmware: the
> kernel is patched in RAM only, and root is gone after a reboot. A failed
> attempt ends in a reboot — pull the stick and the TV boots normally.
>
> On the **Q60R (T-MSM)** there is an optional persistence add-on that survives
> cold boots without the stick. It writes only to `/opt` (plus a transient
> unit in `/run`) and has a complete rollback:
> [`docs/PERSISTENCE.md`](docs/PERSISTENCE.md).

## Quick start

```sh
docker build -t sammysayssudo/builder:1 docker/   # once (~1 min)
./build-stick.sh q800t          # NikeM/NikeL (2020)
./build-stick.sh tv             # T-MSM (2019)
```

The image pins the whole toolchain (python3, mtools, exfatprogs, qemu-user,
binutils-arm, unzip), so builds are reproducible and take seconds instead of
re-installing packages every time. `build-stick.sh` builds it on first use if
it is missing.

Result: `out/<profile>.img` (76 MiB) plus its SHA-256. Requirements: Docker and
an SSH key pair — your public key (`~/.ssh/id_ed25519.pub`) ends up in the image.

Write the stick (macOS):

```sh
diskutil unmountDisk /dev/disk4
sudo dd if=out/q800t.img of=/dev/rdisk4 bs=4m
sudo sync && diskutil eject /dev/disk4
```

Plug it into the TV (hot-plug is enough), then:

```sh
ssh -i ~/.ssh/id_ed25519 root@<TV-IP> 'id; uname -srm'
# uid=0(root) … / Linux 4.1.10 armv7l
```

## Supported platforms

| Platform | Example devices | Kernel | Profile | Status |
|---|---|---|---|---|
| [T-MSM (Muse.M, 2019)](docs/Q60R.md) | Q60R, Q70R | 4.1.10 | `tv` | ✅ verified on hardware |
| [NikeM/NikeL (2020)](docs/Q800T.md) | Q800T | 4.1.10 | `q800t` | ⚠️ image built + internally verified, hardware test pending |
| [KantSU2 (2023)](docs/FRAME.md) | The Frame LS03C | 5.4.77 | — | ❌ analysis done, chain missing |

## What you need — and where to get it

Everything is public; nothing has to be bought or requested.

| Item | Where it comes from |
|---|---|
| **Firmware** for *your* model | Samsung support page: `samsung.com/<region>/support/model/<MODEL>/` → "Upgrade File (USB type)" → `T-XXXX.zip` |
| **Decryption keys** | `unixtract` (public; built-in key set covers MSD10/MSD11, NKL/NKM, NKM2, PTM*, KSU2EC, …) |
| **Rootfs unpacker** | `vdfs-unpack` (public, VDFS4) |
| **Kernel symbols** | extracted from the firmware's `uImage` via `__ksymtab` |
| **Builder / chain** | `builder/` in this repo (upstream: Luminger, AGPL-3.0) |
| **Tools to run it** | Docker (or Debian/Ubuntu with the listed packages), `git`, `python3` |
| **Hardware** | one USB stick ≥ 128 MB (gets overwritten), an SSH key pair |
| **GPL kernel source** (for the QEMU lab) | <https://opensource.samsung.com/uploadList> → search `QE**LS03` or the platform (`MuseM`, `KantSU2`, `NikeM2`, `PontusM`) → download `<year>_DTV_<Platform>.zip` — see [`docs/ACQUISITION.md` §5](docs/ACQUISITION.md) |

Full details, including how to identify your model and firmware family, are in
[`docs/ACQUISITION.md`](docs/ACQUISITION.md).

**Not** required: a Samsung account, developer mode, a pre-existing root, or
files from anyone else.

## Layout

```
AGENTS.md              working instructions for agents
build-stick.sh         build an image (Docker, one command)
builder/               upstream chain (Luminger, AGPL-3.0), includes profiles tv/q800t
profiles/              addresses + module hashes per platform (JSON)
scripts/
  msd_extract.py       decrypt Samsung upgrade.msd (MSDU11/MuseM)
  verify_tsm_profile.py  verify a profile against an unpacked image
docs/
  ACQUISITION.md       where to get firmware, keys, tools — for any model
  CHAIN.md             how the chain works
  PORTING.md           port to a new TV — 10 steps with pass/fail criteria
  Q60R.md              example: T-MSM, verified
  Q800T.md             example: NikeL, fully worked through
  FRAME.md             example: open case (KantSU2, 5.4.77)
  PERSISTENCE.md       optional Q60R add-on: root without the stick, incl. rollback
  DEBLOAT.md           what root lets you change: ads, heavy apps, UI cards, limits
persist/               optional Q60R persistence: payload + build/stage/verify/rollback scripts
debloat/               ad-hostname blocklist + apply/revert script (runtime-only)
out/                   built images (gitignored)
```

## Porting to another TV

Short version: get the firmware → decrypt → check the modules → kernel symbols →
cave → gadgets → **frame geometry** → profile → image → test.

The full guide with commands and pass/fail criteria is
[`docs/PORTING.md`](docs/PORTING.md). The three examples cover one case each:
verified (T-MSM), worked through (NikeL), and open (KantSU2).

## What the image does

1. **p1** (8 MiB crafted exFAT): a directory entry with a large `num_ext`
   triggers the overflow in `ffsReadDir` (`exfat_core.ko`, `1.1.11p1`).
2. The overflow jumps into an unused code cave holding a control block and a
   kernel stage.
3. The stage patches `SfdUepVerifyFileSignature` (`mov r0,#2; bx lr`), flushes
   the cache, and starts `/bin/bash` via `call_usermodehelper`.
4. **p2** (64 MiB FAT16): `dropbearmulti`, host keys, `authorized_keys`,
   `stage1.sh` — installs Dropbear into `/opt` and starts the service.

Details: [`docs/CHAIN.md`](docs/CHAIN.md).

## Persistence across reboots (optional, Q60R)

The USB chain is deliberately RAM-only. On the Q60R (T-MSM, 1510.0) an optional
add-on keeps root across cold boots without the stick:

- a dotnet service app starts on boot as `owner` (registered in the package
  database with `app_onboot=true`),
- the payload maps **4 KiB** of `/dev/video40` and writes `s_uepStatus = 0`
  (UEP off for this boot),
- a SUID bash bridge (`/opt/.rootsh`) and a patched `systemd-run` start Dropbear
  as a transient **real-root** unit on `:22`.

Deployment, verification, troubleshooting and the complete **rollback** are in
[`docs/PERSISTENCE.md`](docs/PERSISTENCE.md). The scripts are generalized by
`APP_ID`/`APP` and copy the few device files they need from your own TV; the
repository contains no Samsung firmware or binaries. The add-on is
firmware-specific; never reuse its physical addresses on another model or
kernel.

## Debloating (optional)

Once rooted, a TV can be cleaned up: ad and telemetry hostnames blocked through a
bind-mounted `/etc/hosts`, heavy background apps killed, and the "Live TV" source
card explained. Nothing writes to the read-only rootfs — changes live in `/opt`
and in RAM.

```sh
# on the TV (root), after copying debloat/ to /opt/debloat
sh /opt/debloat/apply.sh --status
sh /opt/debloat/apply.sh --hosts     # block ad hostnames (verified)
sh /opt/debloat/apply.sh --revert
```

See [`docs/DEBLOAT.md`](docs/DEBLOAT.md) for what works, what does not
(`iptables` has no `string` module, overlayfs is missing, the Live TV card is a
runtime source entry) and the measured memory numbers.

## Credits and license

**The exploit chain is not our work.** It comes from
[Luminger/samsung-tv-usb-root](https://github.com/Luminger/samsung-tv-usb-root)
(AGPL-3.0-only) — trigger, cave control block, kernel stage, UEP patch, stick
builder and the hardware proof are theirs. `builder/` is an unmodified copy of
that project.

Additional credits: Synacktiv (GreHack 2021) for the container/UEP research,
[theubusu/unixtract](https://github.com/theubusu/unixtract) for decryption keys,
[gtors/vdfs-unpack](https://github.com/gtors/vdfs-unpack) for VDFS4, Dropbear
and musl for the static SSH server in the payload.

This repository adds platform profiles, verification scripts, documentation and
the optional persistence add-on. It is distributed under **AGPL-3.0-only** to
match the upstream work — full details in [`NOTICE.md`](NOTICE.md) and
[`LICENSE`](LICENSE).
