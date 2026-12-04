# The Frame 32" (T-KSU2EC) — open case

Platform: **KantSU2**, 2023, kernel **5.4.77**. Analysis is complete, but the
**chain is missing** — this TV is currently **not rootable** with this toolkit.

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
