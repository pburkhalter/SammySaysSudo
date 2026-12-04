# Persistence: root without the USB stick (Q60R / T-MSM)

**Status:** verified on hardware, 2026-12-04.

| Item | Value |
|---|---|
| TV | Samsung QE65Q60RATXZG (Q60R, 2019) |
| Firmware | `T-MSMDEUC` 1510.0 |
| Kernel | Linux 4.1.10 armv7l |
| Result | cold boot **without** USB stick → Dropbear on `:22`, `ssh root@<TV>` → `uid=0(root)` |
| Writes | `/opt` only (no firmware, no eMMC, no bootloader) |
| Rollback | full, see [Rollback](#rollback) |

This is an **optional post-exploitation extension** for the T-MSM chain. It is
not a new entry point: you deploy it once from the root shell that the USB stick
provides, and after that the TV gives you root on every boot without the stick.

**No Samsung files in this repository.** There is no Samsung firmware, kernel,
library, `systemd-run` binary or app package here. The deployment scripts copy
the few device files they need (`/bin/bash`, `/usr/bin/systemd-run`,
`libsystemd-shared-*.so`) from your own TV at deploy time, and the payload is
built from source. See [Generalization](#generalization).

> **Own device only.** The payload disables UEP for the current boot and keeps a
> keys-only root SSH service running. Treat the TV as a rooted lab device: keep
> the private key safe and do not expose port 22 to untrusted networks.

## At a glance

```
boot
 └─ app framework starts org.example.navi.service  (owner, dotnet zone)
     └─ NaviService.dll  (this repo: persist/Program.cs)
         ├─ map 4 KiB of /dev/video40 at phys 0x40679000
         ├─ write 0 to s_uepStatus (phys 0x40679360)  → UEP off for this boot
         ├─ probe /opt/.rootsh → euid=0
         └─ /opt/systemdbin/systemd-run --uid=0 … dropbear -p 0.0.0.0:22
             └─ dropbear-persist.service (transient, real root, full caps)
```

## How it works

1. **Boot trigger.** The Tizen app framework's `app-boot-manager` starts apps
   whose `app_onboot` flag is set. The service application
   `<app>.service` is a dotnet service (`nodisplay`, `on-boot`) and is launched
   as user `owner` inside the `dotnetzone`.
2. **Payload instead of AOT.** The app's original managed DLL is replaced by
   the payload in `persist/`; the Ahead-Of-Time images (`*.ni.dll`,
   `*.ni.exe`) are renamed so the runtime executes the IL payload.
3. **UEP off, 4 KiB only.** `/dev/video40` is accessible to `owner` (group
   `video`) and maps physical pages through an unchecked `vm_pgoff`. The payload
   maps exactly one page at `0x40679000`, writes `0` to `s_uepStatus` at
   `0x40679360`, reads it back, and unmaps immediately. UEP's binary gate then
   allows unsigned ELF binaries and the SUID bash copy for this boot.
4. **SUID bridge.** `/opt/.rootsh` is a byte copy of `/bin/bash` with mode
   `4755` and SMACK label `_`. Running it as `owner` gives `euid=0`; the payload
   probes it with `id` and retries until the status write is effective.
5. **Real root, port 22.** The app context has **no `CAP_NET_BIND_SERVICE`**,
   so Dropbear cannot bind `:22` directly. The payload therefore starts a
   transient systemd unit as `root`:
   `/opt/systemdbin/systemd-run --uid=0 --unit=dropbear-persist …`.
   The `systemd-run` binary is a copy of the device's own binary with
   `RUNPATH=/opt/systemdlib`, because the `dotnetzone` bind-mounts a dummy over
   `/usr/lib/systemd` and the normal binary cannot find
   `libsystemd-shared-231.so`.

The result is a root Dropbear with real UID 0 and full capabilities, listening
on `0.0.0.0:22`, restarted on every boot by the app hook.

## Requirements

| Requirement | Notes |
|---|---|
| **Root via the USB stick** | Used once for deployment; see [Q60R.md](Q60R.md) and [CHAIN.md](CHAIN.md). |
| **Dropbear assets** | `/opt/bin/dropbearmulti`, `/opt/etc/dropbear/` host keys and `authorized_keys` are installed by the chain's `stage1.sh`. The persistence hook reuses them. |
| **A Tizen .NET app with a service application** | Installed as a system app (or otherwise allowed to autostart), signed with a developer certificate. The examples use `org.example.navi`; pass your own package id as `APP_ID` when building and as `APP` to the scripts. |
| **Manifest** | The service application must exist and be `type="dotnet"`, `nodisplay="true"`, `auto-restart="true"`, `on-boot="true"`. Example: see [App manifest](#app-manifest). |
| **Host tools** | Docker (for the .NET Core 2.1 SDK image), `patchelf` (or Docker as a fallback in `stage-host.sh`), `ssh`, and `sqlite3` on the TV. |
| **Firmware match** | `KERN_PHYS`/`VIDEO_PHYS`/`STATUS_PHYS` default to T-MSM **1510.0**. Verify them before use on any other firmware; see [Addresses](#addresses-t-msm-only). |

### App manifest

```xml
<service-application appid="org.example.navi.service"
                     exec="NaviService.dll"
                     type="dotnet"
                     multiple="false"
                     taskmanage="false"
                     nodisplay="true"
                     auto-restart="true"
                     on-boot="true">
</service-application>
```

The manifest flag alone is not enough: the installed package database must also
have `app_onboot = true` (step 2.5). On the reference TV the database said
`false` although the manifest said `true`, which is why the first cold-boot
attempts did not start the app.

## Part 1 — build the payload

```sh
cd persist
APP_ID=org.example.navi ./build.sh
```

`build.sh` generates `Config.cs` from `Config.cs.template` (app id plus the
three physical addresses), builds `out/NaviService.dll`, and writes
`out/APP_ID`. The defaults are the reference T-MSM 1510.0 addresses; override
them for any other firmware:

```sh
APP_ID=org.example.navi \
  KERN_PHYS=0x40008000 VIDEO_PHYS=0x40679000 STATUS_PHYS=0x40679360 \
  ./build.sh
```

The DLL is small (~9 KiB). It targets `netcoreapp2.1`, which is what the Tizen
5.0 .NET launcher on this TV provides. `Config.cs` and `out/` are gitignored.

On Apple Silicon/ARM hosts the SDK image runs under QEMU. The ARM compiler
occasionally aborts with
`Assertion failed: (dc->base.pc_next & 1) == 0` in
`thumb_tr_translate_insn`; that is a QEMU flake, not a source error. Re-run
`build.sh`.

## Part 2 — stage the TV (once, with the USB stick)

### Scripted path (recommended)

```sh
TV=<TV> APP=org.example.navi ./stage-host.sh
```

Optional environment: `OWNER` (default `tizenglobalapp`), `SSH_KEY`,
`KNOWN_HOSTS`, `DLL`, and `DRY_RUN=1` to print the commands without touching
the TV. The script performs steps 2.1–2.5 below and copies only files that
already exist on the TV: `/bin/bash`, `/usr/bin/systemd-run` and
`/usr/lib/systemd/libsystemd-shared-*.so`. It checks that `out/APP_ID` matches
`APP` before deploying.

The manual steps follow; they document exactly what the script does.

All commands below run in a **root shell obtained with the stick**. Set the
variables first:

```sh
APP=org.example.navi
BIN=/opt/usr/apps/$APP/bin
```

### 2.0 Reusing an already installed app (no new package)

If you cannot (or do not want to) install a new Tizen app, the payload can take
the place of an **existing** on-boot `.NET` app: the mechanism only needs a
managed DLL that the app loads as `owner` at boot.

```sh
# find on-boot apps
sqlite3 /opt/dbspace/.pkgmgr_parser.db \
  "SELECT app_id FROM package_app_info WHERE app_onboot='true';"

# build for that app's package id and target its own DLL name
APP_ID=<app> ./build.sh
TV=root@<TV-IP> APP=<app> APP_DLL=<ThatApp>.dll ./stage-host.sh

# undo
TV=root@<TV-IP> APP=<app> APP_DLL=<ThatApp>.dll ./rollback.sh
```

`APP_DLL` defaults to `NaviService.dll`; the script derives the AOT names
(`<name>.ni.dll`, `<name>.ni.exe`) from it and backs the original up as
`<name>.dll.pre-persistence`. Pick an app whose loss for one boot is acceptable,
and verify with `DRY_RUN=1` first.

### 2.1 Back up the app and the package database

```sh
[ -f "$BIN/NaviService.dll.pre-persistence" ] || \
  cp -p "$BIN/NaviService.dll" "$BIN/NaviService.dll.pre-persistence"
[ -f "$BIN/NaviService.ni.dll" ] && mv "$BIN/NaviService.ni.dll" "$BIN/NaviService.ni.dll.off"
[ -f "$BIN/NaviService.ni.exe" ] && mv "$BIN/NaviService.ni.exe" "$BIN/NaviService.ni.exe.off"
[ -f /opt/dbspace/.pkgmgr_parser.db.bak-persistence ] || \
  cp -p /opt/dbspace/.pkgmgr_parser.db /opt/dbspace/.pkgmgr_parser.db.bak-persistence
```

### 2.2 Install the SUID bash bridge

```sh
cp /bin/bash /opt/.rootsh
chown root:root /opt/.rootsh
chmod 4755 /opt/.rootsh
chsmack -a _ /opt/.rootsh
ls -l /opt/.rootsh        # -rwsr-xr-x root root
chsmack /opt/.rootsh      # access="_"
```

### 2.3 Stage `systemd-run` and its library

The TV's `systemd-run` needs `libsystemd-shared-231.so` from
`/usr/lib/systemd`. That directory is masked inside the dotnet zone, so use a
patched copy with an explicit `RUNPATH`.

On the TV:

```sh
mkdir -p /opt/systemdbin /opt/systemdlib
cp /usr/lib/systemd/libsystemd-shared-231.so /opt/systemdlib/
```

On the host:

```sh
ssh root@<TV> 'cat /usr/bin/systemd-run' > /tmp/systemd-run
patchelf --set-rpath /opt/systemdlib /tmp/systemd-run
ssh root@<TV> 'cat > /opt/systemdbin/systemd-run' < /tmp/systemd-run
```

Tizen's Dropbear has no `sftp-server`, so plain `scp` fails. The `ssh … cat`
form above (also used by `stage-host.sh`) is binary-safe and works without it.

On the TV:

```sh
chmod 755 /opt/systemdbin/systemd-run
ls -l /opt/systemdbin/systemd-run /opt/systemdlib/
```

`/opt/systemdbin` and `/opt/systemdlib` must be visible inside the dotnet
zone; the zone bind-mounts the whole `/opt` read-write, so they are.

### 2.4 Install the payload

From the repository root on the host (set the same `APP` in the host shell):

```sh
APP=org.example.navi
ssh root@<TV> "cat > /opt/usr/apps/$APP/bin/NaviService.dll" < persist/out/NaviService.dll
```

On the TV:

```sh
BIN=/opt/usr/apps/$APP/bin
chown tizenglobalapp:root "$BIN/NaviService.dll"
chmod 755 "$BIN/NaviService.dll"
chsmack -a "User::Pkg::$APP::RO" "$BIN/NaviService.dll"
chsmack "$BIN/NaviService.dll"
ls -l "$BIN/NaviService.dll"
```

If your app is installed under a different owner, use that owner instead of
`tizenglobalapp` — the label must match the package's RO label.

### 2.5 Register the service app for boot

```sh
sqlite3 /opt/dbspace/.pkgmgr_parser.db \
  "UPDATE package_app_info SET app_onboot='true' WHERE app_id='$APP.service';"

sqlite3 /opt/dbspace/.pkgmgr_parser.db \
  "SELECT app_id, app_onboot FROM package_app_info WHERE app_id LIKE '$APP%';"
# <app>.service|true
```

Optional (some TV builds consult this metadata as well):

```sh
sqlite3 /opt/dbspace/.pkgmgr_parser.db \
  "INSERT OR IGNORE INTO package_app_app_metadata(app_id, md_key, md_value)
   VALUES ('$APP.service',
           'http://samsung.com/tv/metadata/appbootingsupport', 'true');"
```

The vconf key `db/volt/last_service_app_booting` is **not** required; in the
reference run it was empty after boot and the app still started from the
package database flag.

## Part 3 — verify with a cold boot without the stick

A "live" test from the stick's own SSH session is not meaningful: the hook
skips its Dropbear start while `:22` is already open, and stopping the stick's
Dropbear would end that session. The cold boot is the real test.

After the cold boot, the scripted check is:

```sh
TV=<TV> ./verify.sh
```

It waits for root SSH, then checks `/opt/media`, `dropbear-persist`, the
Dropbear `Uid:` line and the hook log. `KNOWN_HOSTS` and `SSH_KEY` are
supported if your host keys are not in the default file. The manual checks
follow.

1. Unplug the USB stick.
2. Power-cycle the TV (remote cold boot or mains).
3. Wait until the network is up (~20–60 s).
4. Verify:

```sh
ssh -i ~/.ssh/id_ed25519 root@<TV> 'id; cat /proc/uptime; ls -A /opt/media'
ssh -i ~/.ssh/id_ed25519 root@<TV> 'systemctl status dropbear-persist --no-pager | head -5'
ssh -i ~/.ssh/id_ed25519 root@<TV> 'p=$(netstat -lntp | awk "/:22 /{print \$7}" | cut -d/ -f1); grep -E "^Uid" /proc/$p/status'
```

Expected:

```
uid=0(root) ...
/opt/media          # empty: no stick
dropbear-persist    active
Uid: 0 0 0 0
```

The hook log must contain a new entry from this boot:

```
... start uid=5001 pid=...
... kernel sig 01-C0-A0-E1
... s_uepStatus before=1 after=0
... rootsh probe 0 rc=0 out=... euid=0(root) ...
... starting dropbear via .rootsh
... system rc=0
```

If port 22 stays closed, see [Troubleshooting](#troubleshooting).

## Rollback

Scripted:

```sh
TV=<TV> APP=org.example.navi ./rollback.sh
```

It restores the original app files, sets `app_onboot='false'`, and removes the
persistence-only files. It intentionally does **not** stop `dropbear-persist`
(that would kill your SSH session); power-cycle the TV afterwards.

The same steps manually:

> Do **not** stop `dropbear-persist` from this shell: it is the unit that owns
> your SSH session. It disappears on the reboot at the end; the restored app
> will not start it again.

```sh
APP=org.example.navi
BIN=/opt/usr/apps/$APP/bin

# 1. Restore the original managed DLL and the AOT images.
cp -p "$BIN/NaviService.dll.pre-persistence" "$BIN/NaviService.dll"
[ -f "$BIN/NaviService.ni.dll.off" ] && mv -f "$BIN/NaviService.ni.dll.off" "$BIN/NaviService.ni.dll"
[ -f "$BIN/NaviService.ni.exe.off" ] && mv -f "$BIN/NaviService.ni.exe.off" "$BIN/NaviService.ni.exe"
chown tizenglobalapp:root "$BIN/NaviService.dll" "$BIN/NaviService.ni.dll" "$BIN/NaviService.ni.exe"
chmod 755 "$BIN/NaviService.dll" "$BIN/NaviService.ni.dll" "$BIN/NaviService.ni.exe"
chsmack -a "User::Pkg::$APP::RO" "$BIN/NaviService.dll" "$BIN/NaviService.ni.dll" "$BIN/NaviService.ni.exe"

# 2. Un-register the app from boot. Prefer the targeted update; the backup is
#    only a fallback (it can revert unrelated package changes made since 2.1).
sqlite3 /opt/dbspace/.pkgmgr_parser.db \
  "UPDATE package_app_info SET app_onboot='false' WHERE app_id='$APP.service';"
# Fallback, if you prefer the exact pre-deployment state:
# cp -p /opt/dbspace/.pkgmgr_parser.db.bak-persistence /opt/dbspace/.pkgmgr_parser.db

# 3. Remove the persistence-only artifacts.
rm -rf /opt/systemdbin /opt/systemdlib
rm -f /opt/.rootsh

sync
reboot
```

After the reboot, no root service starts without the stick. The USB chain is
unaffected and can be used to deploy a new version later.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `status=203/EXEC`, dmesg `… is not signed. Sign it.` | UEP is still on and something tried to execute an unsigned ELF from `/opt` (e.g. via `AT-HUB`/`parseinfo.sh`). | Do not use the script/ELF boot route on this platform. UEP is only off after the payload's `s_uepStatus` write; use the .NET boot hook described here. Keep `/opt/etc/parseinfo.sh` original. |
| Dropbear: `Failed listening on '22': Permission denied` | The app context has no `CAP_NET_BIND_SERVICE`; `nsenter --setuid=0` changes the UID but not the capability bounding set. | Start Dropbear through `systemd-run --uid=0` (real root unit), as in `persist/Program.cs`. |
| `systemd-run: error while loading shared libraries: libsystemd-shared-231.so` | `/usr/lib/systemd` is masked inside the dotnet zone. | Use the patched copy in `/opt/systemdbin` with `RUNPATH=/opt/systemdlib`, and place the library in `/opt/systemdlib`. |
| Dropbear: `Login attempt with wrong user root` | Dropbear's **real** UID is still 5001 (only euid 0). | Do not start Dropbear with `.rootsh`/`nsenter` alone; use the transient `systemd-run` unit so the process has real UID 0. |
| App does not start at boot | `app_onboot` is `false` in the package database, or the boot manager skipped the app. | Re-run step 2.5; check `sqlite3 … SELECT app_onboot …` and `systemctl status app-boot-manager`. |
| App starts but the hook log does not appear | The AOT image is still active (the original code runs), or the DLL owner/label is wrong. | Rename `NaviService.ni.dll`/`NaviService.ni.exe` to `.off`; check `ls -l` and `chsmack`. |
| `systemd-run: unrecognized option '--collect'` | systemd 231 on this TV; `--collect` is newer. | Omit `--collect`; `--no-block` is sufficient. |
| `Unknown assignment Restart=always` | The transient-unit property set of this systemd/`systemd-run` build. | Do not set `Restart=` on the transient unit. If you need restart-on-crash, write a unit file under `/run/systemd/system` and start it with `systemctl`. |
| Port 22 is open but root login fails | The listener belongs to a non-root Dropbear (e.g. started directly by the app). | Check `/proc/<pid>/status`: `Uid:` must be `0 0 0 0`; start through `systemd-run`. |

## Addresses (T-MSM only)

| Symbol | Virtual | Physical | Use |
|---|---|---|---|
| kernel signature page | `0xC0008000` | `0x40008000` | read-only sanity probe |
| `s_uepStatus` page | — | `0x40679000` | 4 KiB `mmap` window |
| `s_uepStatus` | `0xC0679360` | `0x40679360` | write `0` |

The mapping is `phys = virt - 0x80000000` for this kernel. The payload reads the
first four bytes of the kernel image (`01 C0 A0 E1` on the reference unit) and
logs them; treat a different signature as a warning that the addresses do not
belong to this firmware.

**Do not reuse these addresses on another model, firmware version or kernel.**
They are not in the USB image profiles because the persistence hook is a
separate, firmware-specific add-on. Derive them from the matching `uImage`
first (see [Q60R.md](Q60R.md) and [PORTING.md](PORTING.md)).

## Generalization

The add-on is parameterized by one app id and three physical addresses, plus
the usual SSH knobs:

| Variable | Used by | Default / reference |
|---|---|---|
| `APP_ID` | `build.sh` (becomes `Config.APP_ID`) | required (example `org.example.navi`) |
| `KERN_PHYS` | `build.sh` | `0x40008000` (T-MSM 1510.0) |
| `VIDEO_PHYS` | `build.sh` | `0x40679000` (T-MSM 1510.0) |
| `STATUS_PHYS` | `build.sh` | `0x40679360` (T-MSM 1510.0) |
| `TV` | all host scripts | required |
| `APP` | `stage-host.sh`, `rollback.sh` | required; must match `out/APP_ID` |
| `OWNER` | `stage-host.sh`, `rollback.sh` | `tizenglobalapp` |
| `SSH_KEY` | all host scripts | `~/.ssh/id_ed25519` |
| `KNOWN_HOSTS` | all host scripts | `~/.ssh/known_hosts` |
| `DRY_RUN` | `stage-host.sh`, `rollback.sh` | `0` |

`build.sh` writes the app id to `out/APP_ID`; `stage-host.sh` refuses to deploy
a DLL built for a different app. The physical addresses remain
firmware-specific — the defaults are only valid for the reference T-MSM 1510.0
unit (see [Addresses](#addresses-t-msm-only)).

The repository intentionally contains no vendor files. At deploy time the
scripts take `/bin/bash`, `/usr/bin/systemd-run` and
`/usr/lib/systemd/libsystemd-shared-*.so` **from the TV itself**; the patched
`systemd-run` and the generated `Config.cs`/DLL are not committed.

## Security notes

- **UEP is off for the whole boot.** The status is not restored; a reboot is the
  only way back to the original state.
- **Root SSH is keys-only** (`-s -g`), but it is reachable on `0.0.0.0:22` from
  the whole LAN. Use a dedicated key, keep it off shared machines, and put the
  TV in a trusted VLAN if possible.
- **`/opt/.rootsh` is a SUID root shell.** Any process that can execute it as
  `owner` gets euid 0. That is the intended bridge, but it removes the local
  privilege boundary for the `owner` account.
- **No firmware writes.** Everything lives in `/opt` (and `/run` for the
  transient unit). Rollback removes it completely; the TV boots the original
  system afterwards.

## Reference artifacts (1510.0)

These are the exact artifacts from the verified unit. They are reference
values only: rebuild the payload and regenerate `systemd-run`/`.rootsh` from
your own unit. The library name (`libsystemd-shared-231.so`) depends on the
device's systemd version.

| Artifact | Size | MD5 |
|---|---|---|
| `NaviService.dll` (payload) | 8'704 B | `21ca7f419e4cfa930350f1c9af011585` |
| `/opt/systemdbin/systemd-run` (patched) | 30'284 B | `1bb2a20eb910065d6650c28953128f2f` |
| `/opt/systemdlib/libsystemd-shared-231.so` | 1'338'500 B | `aa358fd59ff027c2b40a4f1e046977e8` |
| `/opt/.rootsh` | 583'612 B | `6bc640c2fe3984df38853d17fe9af15b` |

A payload rebuilt from this repository will have a different hash: `Config.cs`
is generated per deployment and the source layout differs from the original
manual build. The reference hash is only useful to identify the verified unit.

## Files in this repository

| File | Purpose |
|---|---|
| `persist/Program.cs` | The boot payload (C#, `netcoreapp2.1`) |
| `persist/Config.cs.template` | App id + physical addresses, filled in by `build.sh` |
| `persist/ilpayload.csproj` | Project file; assembly name `NaviService` so it can replace the app DLL |
| `persist/build.sh` | Build `out/NaviService.dll` for one `APP_ID`/address set |
| `persist/stage-host.sh` | Deploy to a USB-rooted TV from the host |
| `persist/verify.sh` | Verify the no-stick cold boot |
| `persist/rollback.sh` | Restore the original app and remove the add-on |
| `persist/README.md` | Short script overview and quick start |
| `docs/PERSISTENCE.md` | This guide |

---

Part of SammySaysSudo, AGPL-3.0-only; see [`../LICENSE`](../LICENSE).
