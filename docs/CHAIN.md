# CHAIN — how the USB root works

Described for T-MSM (Muse.M, kernel 4.1.10) and NikeM/NikeL (same kernel
generation). Numbers come from the profiles in `profiles/`.

## Overview

```
USB stick
 ├─ p1  8 MiB crafted exFAT: a directory entry with a large num_ext
 └─ p2  64 MiB FAT16: dropbearmulti, host keys, authorized_keys, stage1.sh

TV boots / stick is plugged in
 └─ storaged mounts p1 and reads the directory
     └─ exfat_core.ko: ffsReadDir copies directory entries into a stack buffer
        — the count (num_ext) is not validated
         └─ the overflow overwrites saved registers: r4/sp/pc
             └─ pc points at an `ldm ip,{…}` gadget in the kernel
                 └─ cave copy: control block + stage are copied into an
                    unused code cave, cache is flushed
                     └─ stage patches the UEP check (mov r0,#2; bx lr)
                         └─ call_usermodehelper starts /bin/bash
                             └─ bash reads stage1.sh from p2 (stdin)
                                 └─ stage1 installs Dropbear into /opt
```

## The pieces

### 1. Trigger (p1)

`ffsReadDir` (Samsung's exFAT driver, version `1.1.11p1` from 2013) walks the
directory entries and copies the names into a fixed stack buffer. The number of
follow-on entries (`num_ext`) controls the copy length and is not checked
against the buffer size.

- The overflow threshold and frame geometry are **module-specific**.
- On T-MSM/NikeL the saved registers sit at `+520` (r4/r6), `+552` (sp) and
  `+556` (pc), relative to the name buffer.
- The trigger is a hand-built exFAT (`builder/tools/mk_trigger.py`): boot
  region, FAT, bitmap, upcase table, and one directory with the right
  `num_ext`. No `mkfs` involved.

### 2. Control block (cave blob)

The first `ldm` loads registers from the name buffer. The control block
(`builder/tools/build_cave_blob.py`) lays out:

| Offset | Content |
|---|---|
| +0 | LDM frame: r2 (copy destination), r3 (`memcpy`), r4 (length), … |
| +40 | copy-window exit frame: moves `pc` onto the cave |
| +80 | `save_r1` frame: preserves the runtime `r1` |
| +108 | stage-0 (cache flush) |
| +132 | flush-wrapper frame |
| +152 | payload (kernel stage) |

The cave is a fixed, unused `.text` region (`0xC0008358..0xC0009000` on both
T-MSM and NikeL — 3240 zero bytes).

### 3. UEP patch

Samsung verifies an RSA signature on every `exec` (UEP/SFD). The verification
function `SfdUepVerifyFileSignature` starts with a normal prologue; the stage
overwrites the first 8 bytes with

```
e3a00002   mov r0, #2      ; SF_STATUS_UEP_SIGNATURE_CORRECT
e12fff1e   bx  lr
```

Per-platform address: T-MSM `0xC01D49B8`, NikeL `0xC01DE028`. Unsigned binaries
(Dropbear) can then be executed.

### 4. Starting bash

The stage calls `call_usermodehelper` with `/bin/bash -c "<command>"`. The
command waits for `stage1.sh` on p2 and feeds it to bash via stdin:

```sh
while [ ! -r /opt/media/USBDriveA2/stage1.sh ]; do sleep 1; done
export P2=/opt/media/USBDriveA2
/bin/cat $P2/stage1.sh | /bin/bash -s
```

Important: UEP verifies **script files**, but not **stdin** — hence
`cat … | bash -s` instead of `bash stage1.sh`.

### 5. stage1 (p2 → /opt)

`stage1.sh` is idempotent:

1. atomic boot guard (`/tmp/.samsung-usb-rooted`),
2. lazy-unmount p1,
3. copy `dropbearmulti`, `authorized_keys`, host keys into `/opt`,
4. write `/run/systemd/system/dropbear-root.service` and start it,
5. optional beacon (reverse shell).

## Why not USB2Shell (CVE-2026-98232)?

USB2Shell is a *different* bug on the same entry point. It abuses SCSI
Command Duration Limits (`scsi_cdl_enable()`, `/sys/block/<dev>/device/cdl*`),
a feature that only exists in **Linux >= 6.5**. The TVs here run 4.1.10 (2019)
and 5.4.77 (2023); on the 4.1.10 device there are no CDL sysfs nodes at all, so
the bug cannot be reached. Verified on hardware.

This chain instead uses Samsung's out-of-tree exFAT driver (`1.1.11p1`), whose
`ffsReadDir` lacks a bounds check on `num_ext` — a bug that survives from 2013
into the 5.4 kernels. Same idea (plug in a stick, corrupt the kernel), different
component.

## Reaching the vulnerable code path

Mounting the stick is not enough on every set. A stock media player can list the
volume (thumbnails, `PROBE.PNG`) without ever calling the exFAT name-extraction
path that overflows — verified on a Q800T, where only an explicit
`tizen.filesystem.resolve(…).listFiles()` from a Tizen app triggered it.

Practical rule: the trigger fires when something **enumerates the crafted
directory through the kernel exFAT driver**. If nothing happens, use an app that
lists the directory; do not assume the mount failed.

## Why this is calibration-free

The chain uses **no** hardcoded stack address: the overflowing task's `ip`
pointer points at the name buffer at runtime, and the control block only works
with relative offsets inside it. Fixed addresses exist only for kernel
functions, the cave and the UEP gate — those are per firmware and must be
determined (`docs/PORTING.md`).
