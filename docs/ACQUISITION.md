# ACQUISITION — where to get everything, for any model

This page answers the practical question: *I have a Samsung TV, what do I need
to fetch before I can build a stick?* Nothing here requires an account, a
purchase, or a contact.

## 0. Identify your TV

Two values matter: the **model code** and the **firmware family**.

| How | What you get |
|---|---|
| Sticker on the back of the TV | model code, e.g. `QE65Q60RATXZG` |
| TV menu: Settings → Support → About this TV | model code, firmware `T-XXXXYYY-NNNN.N`, and the **"Open Source Licence" button** — the definitive list of GPL package names for *your* firmware |
| TV menu: Settings → Support → Open Source Licence | release names to search in the Samsung GPL portal |
| Network: `curl http://<TV-IP>:8001/api/v2/` | `modelName`, sometimes firmware |
| "Open Source Licence" button in *About this TV* | release names (kernel, u-boot, busybox) for step 5 |

The firmware prefix (`T-MSM…`, `T-NKM…`, `T-KSU2…`, `T-PTM…`) identifies the
platform generation. The chain is only as good as that generation:

| Prefix | Generation | Kernel (typical) | Status here |
|---|---|---|---|
| `T-MSM` | 2019 Muse.M | 4.1.10 | ✅ verified (`tv`) |
| `T-NKL` / `T-NKM` | 2020 NikeL/NikeM | 4.1.10 | ⚠️ built, not hardware-tested (`q800t`) |
| `T-NKM2` | 2021 NikeM2 | 4.1.10 | untested — same approach |
| `T-PTM` | 2022 Pontus | 5.4.x | untested — needs a port |
| `T-KSU2` | 2023+ KantSU2 / KantSU2e | 5.4.77 | ❌ firmware keys after 2023 are not public — no kernel to derive from |

If your prefix is not listed, start at `docs/PORTING.md` step 1 — the workflow
is the same, only the constants differ.

## 1. Firmware image

Samsung publishes USB upgrade packages per model:

```
https://www.samsung.com/<region>/support/model/<MODEL>/
```

Look for **"Upgrade File (USB type)"** — it downloads `T-XXXXYYY.zip`
(e.g. `T-MSMDEUC.zip`, `T-NKMDEUC.zip`). Inside:

```
T-XXXXYYY/image/info.txt      family, version, build date, key type, partitions
T-XXXXYYY/image/upgrade.msd   encrypted container (all partitions)
```

The download is public and needs no account.

## 2. Decryption

The container is AES-encrypted with a per-platform key. Two public routes:

**a) `unixtract`** (Rust, public) — ships a key file with entries for many
platforms (`MSD10`, `MSD11`, `NKL`, `NKM`, `NKM2`, `PTM*`, `KSU2EC`, …):

```sh
git clone --depth 1 https://github.com/theubusu/unixtract
cd unixtract && cargo build --release
./target/release/unixtract upgrade.msd out/
```

**b) `scripts/msd_extract.py`** in this repo — for MSDU11/MuseM (2019) images.

Output: `uImage` (kernel), `platform.img` (rootfs), `dtb.bin`, `ddr.init`,
`secos*.bin`, `sign.bin`.

If no key matches, the key file of `unixtract` can be extended with a key
obtained through the documented TrustZone unwrapping path — out of scope here.

## 3. Root filesystem

`platform.img` is a VDFS4 file system:

```sh
git clone --depth 1 https://github.com/gtors/vdfs-unpack
cd vdfs-unpack && cargo build --release
./target/release/vdfs-unpack platform.img rootfs/
```

Result of interest: `root/usr/lib/modules/<kernel>/kernel/exfat_core.ko` and
`exfat_fs.ko`.

## 4. Kernel symbols

```sh
python3 - <<'EOF'
import struct
d=open('uImage','rb').read()
magic,hcrc,t,size,load,ep,dcrc,os_,arch,typ,comp,name=struct.unpack('>IIIIIIIBBBB32s', d[:64])
print(name.rstrip(b'\0'), hex(load), size)
open('/tmp/kernel.bin','wb').write(d[64:64+size])
EOF

python3 builder/tools/ksymtab_scan.py /tmp/kernel.bin 0xC0008000 \
  call_usermodehelper memcpy v7_coherent_kern_range \
  schedule_timeout_uninterruptible SfdUepVerifyFileSignature
```

Adjust the base address if your kernel is not loaded at `0xC0008000`
(the `print` above gives the physical load address).

## 5. Kernel source (needed for the QEMU lab)

### 5.1 The TV names the release

1. **Settings → Support → About this TV**
2. Press **"Open Source Licence"**
3. Read the URL inside the dialog:

```
http://opensource.samsung.com/opensource/<RELEASE>_0/seq/0
```

4. Copy `<RELEASE>` — for example `24_DTV_KantSu2e`.

That string is the exact GPL release the firmware was built from. It is more
reliable than any keyword search.

### 5.2 Download the ZIP

1. Open <https://opensource.samsung.com/uploadList> in a browser (the site
   answers `403` to scripts).
2. Paste the release string into the search field, e.g. `24_DTV_KantSu2e`.
3. In the matching row, take the ZIP from the **Source** column:
   `24_DTV_KantSu2e.zip`.
4. The archive is a few hundred MB — the browser download takes a while.

Opening the URL from the TV leads to the same download page.

### 5.3 Verify before using it

```sh
unzip -q 24_DTV_KantSu2e.zip -d /tmp/ksu2e
grep -E "^(VERSION|PATCHLEVEL|SUBLEVEL)" /tmp/ksu2e/*/Makefile
ls /tmp/ksu2e/*/arch/arm/configs/ | head
```

- The kernel version must equal the one in the TV's `uImage` (e.g. `5.4.77`).
- If it does not match, the ZIP belongs to a different build — do not use it.

### 5.4 What you get

A Linux kernel tree with Samsung's patches (`arch/arm/configs/*_defconfig`,
`drivers/…`). Together with the shipped modules it lets `builder/lab/` build a
kernel with the vendor ABI, so vermagic and struct offsets match the TV.

Useful when porting: struct offsets, the exFAT driver source, the UEP
implementation. Vanilla sources: <https://kernel.org>.

### 5.5 Fallback: search by hand

Use only if the "Open Source Licence" dialog is unavailable.

**Search patterns** (the box accepts wildcards):

```
LS03C             # model family, all regions
32LS03C           # size + family
QE**LS03          # EU prefix only
MuseM  KantSU2  KantSU2e  NikeM2  PontusM  RoseM
```

**Result columns:** `Model | Version | Description | Source | Announcement | Inquiry`.
`Model` lists supported model patterns, `Description` names the platform,
**`Source`** holds the ZIP (`<year>_DTV_<Platform>.zip`).

**Do not search only `QE**`.** The `Model` column mixes regional prefixes
(`QE**` EU, `GQ**` DE, `QN**`/`UN**` US, `UA**`/`KU**` APAC).
`QE**LS03C` returns nothing even when the release exists, because the entry may
list the model as `GQ32LS03C…`. Search the bare family (`LS03C`).

**Platform by firmware prefix:**

| Firmware prefix | Platform | Typical ZIP |
|---|---|---|
| `T-MSM` (2019) | Muse.M | `19_DTV_MuseM.zip` |
| `T-KSU2` / `T-KSU` (2020–2024) | KantSU2 / **KantSU2e** | `20_DTV_KantSU2.zip`, `21/22/24/25/26_DTV_KantSU2e.zip` |
| `T-NKL` / `T-NKM` (2020) | NikeL / NikeM | `2x_DTV_NikeM*.zip` |
| `T-NKM2` (2021) | NikeM2 | `21_DTV_NikeM2.zip` |
| `T-PTM` (2022) | PontusM | `25_DTV_PontusM.zip` / `26_…` |
| `T-Rose` (2024+) | RoseM | `25_DTV_RoseM.zip` |

**`KantSU2` vs `KantSU2e`.** Different release families with different keys.
The `info.txt` of your firmware says which one you have: `used key type` —
`KSU2E Board rel key` means **KantSU2e**. Note that Samsung switched to new
release keys after 2023 (`KantSU2e 2024/2025 TV rel key`); those are not in the
public key set, so newer firmwares cannot be decrypted.

**Match the installed build.** *About this TV* shows e.g.
`T-KSU2ECDEUC-0080-2032.8`; Samsung ships OS upgrades separately
(`…_OSU_0080.zip`, `…_OS_0090.zip`), so a TV often runs a newer build than the
base ZIP on the support page. Take the release the licence dialog names, not
the newest one you find.

**If the exact year is missing:** Samsung does not publish every year of every
line. Take the nearest year **of the same family** and verify the kernel
version after download. The exFAT driver and UEP code are stable across
adjacent years, and the final addresses are always re-derived from the user's
own `uImage` anyway.

## 6. Tools and hardware

| Item | Notes |
|---|---|
| Docker + `docker/Dockerfile` | one image with every package; `docker build -t sammysayssudo/builder:1 docker/` |
| `git`, `python3` | analysis helpers in `scripts/` and `builder/tools/` |
| USB stick ≥ 128 MB | completely overwritten; cheap is fine |
| SSH key pair | `ssh-keygen -t ed25519`; the public key goes into the image |

The stick layout produced by `build-stick.sh` uses the same scheme as the
upstream project (p1 exFAT trigger, p2 FAT16 payload) — see
`builder/docs/USB-STICK.md`.

## 7. What you do **not** need

- No Samsung account, no developer mode, no service remote.
- No pre-existing root or shell on the TV.
- No files from other people — firmware and tools are all public.
- No firmware flashing: the chain patches RAM only.
