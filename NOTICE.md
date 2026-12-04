# NOTICE — credits, origin, licenses

This repository is a **derivative work**. The exploit chain itself was not
developed here — it is the published work of others. This file credits every
upstream component and states its license.

## Upstream components

| Component | Used as | License | Notes |
|---|---|---|---|
| **[Luminger/samsung-tv-usb-root](https://github.com/Luminger/samsung-tv-usb-root)** | `builder/` — **unmodified copy** (commit `223f1cd`, 2026-09-09) | **AGPL-3.0-only** | The exFAT `num_ext` trigger, cave control block, kernel stage, UEP patch, stick builder, QEMU lab and hardware proof (Q70R/T-MSM) are all their work. Full text: `LICENSE`, `builder/LICENSE`, `builder/LICENSES/`. |
| **[Synacktiv — GreHack 2021](https://halloween.synacktiv.com/sites/default/files/2021-11/GreHack2021_Rooting_Samsung_Q60T_Smart_TV.pdf)** / [samsung-q60t-exploit](https://github.com/synacktiv/samsung-q60t-exploit) | Research reference | No license file (public research) | Source for the MSDU container / TLV structure and the UEP analysis. `scripts/msd_extract.py` is our own implementation based on that published format description — no code copied. |
| **[theubusu/unixtract](https://github.com/theubusu/unixtract)** | External tool, **not shipped** | GPL-3.0 | Decrypts Samsung firmware containers; its built-in key set (`keys.ukf`) covers MSD10/11, NKL/NKM, NKM2, PTM*, KSU2EC. |
| **[gtors/vdfs-unpack](https://github.com/gtors/vdfs-unpack)** | External tool, **not shipped** | MIT | Unpacks Samsung's VDFS4 root file systems. |
| **[Dropbear](https://github.com/mkj/dropbear)** (Matt Johnston) | `builder/payload/dropbearmulti` (shipped binary) | Dropbear license (`builder/LICENSES/Dropbear.txt`) | Static SSH server placed in the stick payload. |
| **musl libc** | Static libc for the Dropbear build | MIT (`builder/LICENSES/musl.txt`) | — |

## What this repository adds

| Path | Content | Author |
|---|---|---|
| `build-stick.sh` | wrapper around the upstream builder | this repo |
| `profiles/*.json` | addresses + module hashes for T-MSM and NikeL, machine-readable | this repo |
| `scripts/msd_extract.py` | MSDU11 decryption (MuseM), own implementation | this repo |
| `scripts/verify_tsm_profile.py` | profile verification against an unpacked image | this repo |
| `docs/` | acquisition guide, chain description, porting guide, three worked examples | this repo |
| `docs/PERSISTENCE.md` + `persist/` | optional T-MSM persistence (root without the stick) | this repo |
| `AGENTS.md` | working instructions for agents | this repo |

The port to **NikeL/T-NKMDEUC** (profile `q800t`) was derived from a firmware
image (`__ksymtab` scan + pattern search) and checked against the upstream
compatibility matrix.

## License of this repository

The repository as distributed is licensed **AGPL-3.0-only**, matching
`builder/`, so that the combined work stays under one license. See `LICENSE`
(full AGPL-3.0 text) and `builder/LICENSE`.

If you redistribute a built stick image, note that it contains Dropbear
(Dropbear license) and the upstream payload scripts (AGPL-3.0).

## Deliberately not included

No Samsung firmware, no decrypted images, no stock kernel modules, no device
dumps, no private keys. All of that is publicly obtainable (Samsung download
center, GPL sources) or device-specific — see `docs/ACQUISITION.md`.

## Usage

Own devices only. The chain patches RAM exclusively; no firmware is modified.
Failures are reversible by pulling the stick.
