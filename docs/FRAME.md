# The Frame 32" (T-KSU2EC) — open case

Platform: **KantSU2**, 2023, kernel **5.4.77**. Analysis is complete, but the
**chain is missing** — this TV is currently **not rootable** with this toolkit.

## Acquisition update (2026-12-04)

The TV's own licence dialog names the GPL release:

```
http://opensource.samsung.com/opensource/24_DTV_KantSu2e_0/seq/0
```

- `24_DTV_KantSU2e.zip` (901 MB) contains `linux_kernel.tgz` — **Linux 5.4.249**
  with Samsung patches, a **prebuilt `uImage`/`zImage`**, `KANTSU2E_release_defconfig`,
  the full `security/sfd/` UEP source and Samsung's `gcc.tar.gz`.
- The TV runs `T-KSU2ECDEUC-0080-2032.8`. That firmware image uses a **new key**
  ("KantSU2e Board 2024 TV rel key") that `unixtract` does **not** have
  (`No matching key found`) — so the shipped 0080 kernel/modules cannot be
  decrypted. Use the GPL prebuilt 5.4.249 kernel as the reference instead.
- **Vulnerability confirmed in source**: `get_entry_set_in_dir()` sets
  `num_entries = file_ep->num_ext + 1` (u8, up to 256) and
  `exfat_get_uni_name_from_ext_entry()` loops over it writing `15 u16` per entry
  into the caller's 520-byte stack buffer — no upper bound. Same class as 5.4.77.
- **`s_uepStatus` found in source**: `security/sfd/uep/SfdUepHookHandlers.c:130`
  (`static Int s_uepStatus = 1;`, gate at line 1383) — the persistence approach
  transfers once root works.

### 5.4.249 addresses (prebuilt kernel from the GPL package)

| Symbol | Address |
|---|---|
| `call_usermodehelper` | `0xC0046BE0` |
| `memcpy` | `0xC078B480` |
| `v7_coherent_kern_range` | `0xC0022848` |
| `schedule_timeout_uninterruptible` | `0xC07BABA4` |
| `SfdUepVerifyFileSignature` | `0xC02E3A00` (prologue identical to 4.1.10) |
| `ldm` gadget (`9ce79ce8`) | `0xC07D56BC` |
| Cave (zero run) | `0xC00082E0` .. `0xC0009000` (3360 B) |
| `save_r1` candidates | `0xC0028560`, `0xC01453B0` (with epilogue; the 4.1.10 stub pattern is absent) |
| `copy_window` candidates | `0xC01B949C` (`src=ip`, `dst=r8`), `0xC01CF774` (`dst=r6`, `src=r7`) |

### Lab build notes (learned the hard way)

- **Do not extract the tarball on a case-insensitive filesystem.** APFS merges
  `xt_DSCP.h`/`xt_dscp.h` and the tree stops compiling. Extract inside a Docker
  volume (case-sensitive).
- The tree builds with **GCC 12** (Debian bookworm `gcc-arm-linux-gnueabi`) only
  with `KCFLAGS="-Wno-error"`; Samsung's tree enables warnings-as-errors.
- `KANTSU2E_release_defconfig` has **`CONFIG_EXFAT_FS` unset**: the TV uses
  Samsung's split `exfat_core`/`exfat_fs` modules, whose **source is not in the
  GPL package**. The staging driver in the tree is the same code lineage and can
  be built as a module (`CONFIG_EXFAT_FS=m`) for lab validation.

## What is known

| Item | Value |
|---|---|
| Model | QE32LS03CBUXXN (The Frame LS03C, 2023) |
| Firmware | `T-KSU2ECDEUC` 2000.2 (build 2024-08-20), download center |
| Key | `unixtract` built-in **`KSU2EC`** (format `aes-256-cbc-sha512`) |
| Kernel | `Linux 5.4.77`, load `0x40008000`, 9.6 MB |
| Rootfs | VDFS4 (`Tizen_VDFS_2023.production.key`) |
| `exfat_core.ko` | 64'830 B, `6bceb1d4…`, driver `1.1.11p1`, vermagic `11892759` |
| `exfat_fs.ko` | 33'598 B, `a5deeb16…` |
| `ffsReadDir` | global @ `0x2bb4`, 1588 B, stack frame `0x26c` |

## Image built (2026-12-04)

`./build-stick.sh frame` produces `out/frame.img` with the profile below
(verified in the image: `ldm`, `copy_window`, `save_r1`, `wrapper`, `umh`,
`park`, `uep`, `coherent`, `DEST` all present).

| Constant | Address |
|---|---|
| `umh` | `0xC003F69C` |
| `park` | `0xC071AB38` |
| `uep` | `0xC028644C` |
| `coherent` | `0xC001E288` |
| `ldm` | `0xC0733F3C` |
| `copy_window` | `0xC0378BC8` |
| `save_r1` | `0xC00AB63C` |
| flush wrapper (4 KiB, returns via `sp`) | `0xC0013938` |
| cave | `0xC0008360` .. `0xC0009000` |
| trigger puts | `524` (r5 = DEST), `528`, `548`, `552`, `556` |

**Blob layout for this kernel** (10-register epilogues, no 28-byte wrapper):
`frame1` and `store_frame` are 10 words each, `STAGE0` at `CAVE+80`, payload at
`CAVE+104`; the 4 KiB wrapper flushes `[STAGE0, STAGE0+0x1000)` and returns
through `sp`, so the flush frame lives at `FAKE_SP` and the copy length grows to
`FAKE_SP+20-DEST` (2640 bytes → `num_ext` is derived automatically).

**First hardware test (2026-12-04): the trigger fires.** With the stick in the
One Connect Mini's USB port and a Tizen app enumerating the volume, the TV
rebooted — and then kept rebooting (boot loop): the stage waited for
`/opt/media/USBDriveA2/stage1.sh`, which does not exist on this model, so the
watchdog reset it and the next boot triggered again. Pulling the stick recovers.

Fix: the frame stage now searches **any** `/opt/media/*/stage1.sh` instead of a
fixed path (`while :; do for f in /opt/media/*/stage1.sh; ...`), so the mount
name of the model does not matter.

**Not tested on hardware.** Two risks: (1) the kernel addresses are from the
OSU-0080 `uImage` (5.4.77, build 2024-09-22) — if the TV runs a different build,
they are wrong; (2) the 4 KiB wrapper's return path is only verified by
disassembly, not on the device.

Entry point: like the Q800T, the trigger needs something that enumerates the
crafted directory through the exFAT driver (a Tizen app); a stock media player
may not reach the copy path.

## Offline chain emulation (`tools/emu_chain.py`)

The fastest way to debug the blob is to emulate the chain, not to reboot a TV.
The harness loads the kernel image, places the cave blob in a scratch region,
sets the trigger state (`r5 = DEST`, `fp = CAVE+40`, `sp = FAKE_SP`, `ip = blob`,
`pc = ldm`) and steps through:

```
python3 tools/emu_chain.py <kernel.bin> <cave.bin> <memcpy> <umh> <ldm> <coherent>
```

It hooks `memcpy` (implements it), `coherent` (no cache → no-op) and
`call_usermodehelper` (stops). With the current profiles both known kernels
(2000.2 and OSU 2024-09) reach `call_usermodehelper`:

```
[memcpy] dst=0xc00083d8 src=0xc1500000 len=0xa3c
[coherent] skipped (x2)
[umh] reached at 0xc003f468 / 0xc003f69c
```

Two real bugs were found this way in minutes:

1. the frame `copy_window` takes the copy length from **`r2`** (the 4.1.10 one
   moved it from `r4`), so the LDM frame must put `copy_len` in word 0;
2. the 4 KiB flush wrapper returns through `sp`, so the flush frame must sit
   exactly at `FAKE_SP` — it was 20 bytes off.

Requires `unicorn` (pip). Run it in a venv.

## What is missing

1. **Frame geometry:** `ffsReadDir` uses a different stack frame (`0x26c`
   instead of the T-MSM size). The saved-register offsets (`+520/+552/+556` on
   T-MSM) must be re-derived — the trigger's `--put` set depends on them.
2. **Cave:** candidate `0xC0008360` (zero run `0xca0` = 3232 bytes) — not
   verified on the device.
3. **UEP gate:** `SfdUepVerifyFileSignature` @ `0xC0280ECC`; whether the 8-byte
   patch (`mov r0,#2; bx lr`) applies there is unknown.
4. **Hardware test:** none.

## Gadgets (derived 2026-12-04, static analysis)

| Gadget | Address | Instructions |
|---|---|---|
| `save_r1` | **`0xC00A689C`** | `str r1,[r4,#0x18]; strd r2,[r4,#0x10]; sub sp,fp,#40; ldm sp,{r4-r9,sl,fp,sp,pc}` — **10-register frame** |
| `copy_window` | **`0xC0373340`** | `mov r0,r5; mov r1,ip; add r5,r5,r2; bl 0xC06E3020 (memcpy)` then `ldr r3,[fp,#-180]; sub sl,r5,r3; mov r0,sl; sub sp,fp,#40; ldm sp,{r4-r9,sl,fp,sp,pc}` |

Both are **semantic** equivalents; the 4.1.10 byte patterns do not exist in this
kernel. Consequences for the blob and trigger:

- **`copy_window` uses `r5` as destination.** `r5` is not part of the LDM frame,
  so it comes from the overflow at name-buffer offset **524** — the trigger needs
  an extra `--put 524:0xC00083D8` (DEST). Puts 528/548/552/556 stay.
- **`save_r1` returns through a 10-register epilogue**, so `store_frame` grows
  from 7 to 10 words and the layout shifts: `STAGE0 = CAVE+80`, `FLUSH_FRAME =
  CAVE+104`, `FULL = CAVE+124`, `copy_len = 164 + len(payload)`; `frame1[7]`
  (fp) becomes `STORE_FRAME+40`.
- `memcpy` on the Frame is byte-identical to the 4.1.10 one (same code, moved),
  so `r0 = dst` and `r1 = ip + copy_len` after the call — exactly what the
  `save_r1` frame expects.

**Vulnerability: not hardened.** `exfat_get_uni_name_from_ext_entry` (module
`0x1d64`) computes `end = uniname + 30*(num_ext-1)` and never compares
`num_ext` against the 520-byte buffer; the only guards are
`es->num_entries > 2` (`0x1dc4`) and `num_ext > 1` (`0x1dd0`).

**UEP gate:** first 12 bytes identical to the 4.1.10 gate
(`mov ip,sp; push {r4-r9,sl,fp,ip,lr,pc}; sub fp,ip,#4`), only the frame size
differs (`0x7c` vs `0x6c`). The `mov r0,#2; bx lr` patch returns into both
callers (`0xC0281D78`, `0xC0281DD0`) correctly.

## Open risks

1. Injection offset: `ip = fp+0x35c` (1420) is inherited from 4.1.10; the Frame
   frame is 8 bytes larger (`0x26c` vs `0x264`), so 1428 is possible. Must be
   measured at the epilogue (`0x2FE4`).
2. `r5` must survive from the epilogue to `copy_window` — verify dynamically.
3. `strd r2,[r4,#0x10]` writes to `SAVE_IP-8` — harmless, verify alignment.
4. Kernel text writability (`STRICT_KERNEL_RWX`) for the UEP patch.
5. Section residency of both gadgets (avoid `.init.text`).
6. **`flush_wrapper`: no equivalent found.** The 4.1.10 wrapper is
   `add r1,r4,#0x1c; mov r0,r4; bl coherent` (flushes the 24-byte stage-0 block
   before it runs). On the Frame the `BL → coherent` sites use other registers:
   `0xC0013130` (`add r1,r6,#12; mov r0,r6`), `0xC0013934`
   (`add r1,r4,#0x1000; mov r0,r4` — 4 KiB range), `0xC0018B30`
   (`mov r0,r4; str r5,[r1],#4`). Two options, both unvalidated:
   - use `0xC0013938` as the wrapper with `r4 = STAGE0`; a 4 KiB flush covers
     stage-0 and the payload, but the post-`BL` path must return through `fp`
     to the flush frame — not verified.
   - drop the wrapper: point `store_frame`'s `pc` straight at stage-0
     (`mov r0,r4; mov r1,r5; blx coherent; mov pc,r4`), with `r4 = FULL` and
     `r5 = full_end`. Cleaner, but removes the flush of stage-0 itself.

## Already derived

| Symbol | Address |
|---|---|
| `call_usermodehelper` | `0xC003F468` |
| `memcpy` | `0xC06E3020` |
| `schedule_timeout_uninterruptible` | `0xC0712380` |
| `v7_coherent_kern_range` | `0xC001E288` |
| `SfdUepVerifyFileSignature` | `0xC0280ECC` |

## Next step

1. Disassemble `ffsReadDir` (module, `0x2bb4`): prologue, copy loop, destination
   address relative to the name buffer.
2. Derive the trigger `--put` offsets from that (`docs/PORTING.md` step 8).
3. Verify the cave `0xC0008360` on the device (zero bytes in the live kernel).
4. Add a `frame` profile in `builder/tools/*.py` and build the image.
5. Test hot-plug first, cold boot after.

**Risk:** same as everywhere — no flash writes, failure = reboot, pull the
stick. But without verified geometry a blind image is pointless: it would only
reboot.
