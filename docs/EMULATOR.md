# Offline chain emulation

Fast debugging harness for the cave blob: loads a kernel image, places the
blob in a scratch region, sets the trigger state and steps through the chain
with hooks for `memcpy`, the cache flush and `call_usermodehelper`.

```sh
python3 tools/emu_chain.py <kernel.bin> <cave.bin> <memcpy> <umh> <ldm> <coherent>
```

Requires `unicorn` (pip, use a venv).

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

1. some `copy_window` gadgets take the copy length from **`r2`** directly (the
   4.1.10 one moves it from `r4` first), so the LDM frame must put `copy_len`
   in the right word;
2. a wrapper that returns through `sp` needs its frame exactly at `FAKE_SP` —
   the offset is easy to get wrong.

Requires `unicorn` (pip). Run it in a venv.

