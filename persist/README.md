# persist — Q60R boot payload and deployment scripts

Optional no-stick persistence for the T-MSM/Q60R chain. Full guide:
[`../docs/PERSISTENCE.md`](../docs/PERSISTENCE.md).

| File | Purpose |
|---|---|
| `Program.cs` | Boot payload; replaces the app's managed DLL |
| `Config.cs.template` | Template for `Config.cs` (generated, not committed) |
| `build.sh` | Builds `out/NaviService.dll` with `APP_ID` + physical addresses |
| `stage-host.sh` | Deploy from the host to a USB-rooted TV |
| `verify.sh` | Verify a cold boot without the stick |
| `rollback.sh` | Restore the original app and remove the persistence files |

Quick start:

```sh
APP_ID=org.example.navi ./build.sh
TV=<TV-IP> APP=org.example.navi ./stage-host.sh
# unplug the stick, power-cycle, then:
TV=<TV-IP> ./verify.sh
# undo:
TV=<TV-IP> APP=org.example.navi ./rollback.sh
```

All host scripts accept `SSH_KEY`, `KNOWN_HOSTS`, `OWNER` (stage/rollback) and
`DRY_RUN=1`. Transfers use `ssh … cat`, not `scp`: Tizen's Dropbear has no
`sftp-server`.

This directory contains **no Samsung firmware, libraries or app packages**.
`stage-host.sh` copies `/bin/bash`, `/usr/bin/systemd-run` and
`libsystemd-shared-*.so` from the TV itself at deploy time. The built DLL and
the generated `Config.cs` are gitignored.

Part of SammySaysSudo, AGPL-3.0-only; see `../LICENSE`.
