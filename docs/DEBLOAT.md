# DEBLOAT — what root lets you change on a Tizen TV

Everything here was verified on a **Q60R (T-MSM, T-MSMDEUC 1510.0, Linux 4.1.10)**
with the USB-chain root. Anything unverified is marked as such.

> Own device only. Nothing in this document touches firmware; changes live in
> `/opt` and in RAM and disappear on reboot unless you install a boot hook.

## 1. What root gives you

| Capability | Status | Notes |
|---|---|---|
| Shell as `root`, unsigned binaries | ✅ | UEP is patched by the USB chain |
| Read the read-only rootfs | ✅ | `/` is `vdfs ro` |
| Write `/opt` | ✅ | `vdfs rw`, survives reboot |
| **Bind-mount over rootfs files** | ✅ **verified** | `mount --bind /opt/x /usr/.../file` works |
| overlayfs | ❌ | not in the kernel (`/proc/filesystems`) |
| Custom DNS/`/etc/hosts` | ✅ verified | bind mount; `nsswitch: files dns` |
| `iptables` | ⚠️ partial | present, but **no `string` match module** → no SNI filtering |
| Kill apps (`app_launcher -k`) | ✅ | launcher-owned apps may restart |
| Edit package DB (`/opt/dbspace/.pkgmgr_parser.db`) | ✅ | table `package_app_info.app_onboot` |
| Block OTA updates | ✅ (config/iptables) | recommended once rooted |

## 2. Ads

### 2.1 Hostname blocking (recommended, verified)

`/etc/hosts` is consulted before DNS (`files dns`), so a bind-mounted hosts file
blocks ads by name — no DNS server needed:

```sh
# on the TV, as root
mkdir -p /opt/debloat
cp blocklist.hosts /opt/debloat/hosts
mount --bind /opt/debloat/hosts /etc/hosts
getent ahostsv4 samsungads.com     # -> 0.0.0.0
getent ahostsv4 www.google.com     # -> real IP, unaffected
```

`debloat/apply.sh --hosts` does this, `--revert` undoes it. The blocklist lives
in `debloat/blocklist.hosts` (Samsung ad, ACR, telemetry and cloud endpoints).

**Limits:** only covers names looked up through the resolver. Hardcoded IPs and
DoH bypass it.

### 2.2 Firewall (partial)

`iptables` on this kernel has **no `string` match module**, so TLS-SNI filtering
is impossible:

```
iptables -A TVADS -p tcp --dport 443 -m string --string "samsungads.com" ...
iptables: No chain/target/match by that name.
```

IP-based rules are possible but weak (Samsung rotates addresses). Prefer 2.1.

### 2.3 Ad app

`com.samsung.tv.coba.advertise` is the CoBA ad renderer. It is not on-boot; it
starts on demand. `debloat/apply.sh` kills it (repeat on demand or from a boot
hook).

### 2.4 Best option: block at your own resolver

If the TV's DNS already points at a local resolver (AdGuard/Pi-hole), adding the
same names there is cleaner than touching the TV: it survives updates and covers
every device. The TV-side block is the fallback when you cannot change the
resolver.

## 3. Memory / heavy background apps

Measured on the Q60R (1868 MB total):

| Process | RSS | What |
|---|---|---|
| `com.samsung.tv.csfs` | 152 MB | Samsung .NET app (content/cloud sync) |
| `ignitionLaunch` | 103 MB | app launcher (core — keep) |
| `cobalt_launcher` | 88 MB | YouTube launcher (keep if you use YouTube) |
| `org.tizen.ambientapp` | 83 MB | Ambient Mode |
| `netflix-app` | 70 MB | Netflix app (keep if used) |
| AirPlay (2 procs) | 73 MB | AirPlay service (keep if used) |
| `hbbtv_app` | 46 MB | HbbTV |
| `voice-app` | 27 MB | Bixby/voice |

Killing `csfs`, `netflix-app` and `ambientapp` plus stopping AirPlay freed
**~175 MB** (1096 → 924 MB used). `csfs` and Netflix stayed down; **Ambient and
AirPlay came back** — the app framework relaunches background apps, so a
one-shot kill is not permanent. Use `debloat/apply.sh` repeatedly or a boot hook.

`app_onboot` in the package DB is only a partial lever: on the Q60R only 8 apps
carry it (`billing-helper`, `csa`, `ifw-thing`, `ipcontrol-dservice`, `pdss-client`,
`easysetup-daemon`, `rcr-device`, and the persistence service). `csfs`/`ambient`
are started by the framework, not by that flag.

## 4. The "Live TV / Terrestrisch" card

**Symptom:** a source tile for the terrestrial tuner keeps reappearing in the
Home/Smart Hub after being removed.

**What was checked (2019 Q60R):**

| Hypothesis | Result |
|---|---|
| Localized string in app bundles | ❌ not found (`Terrestrisch`, `Live TV`, UTF-16 variants) |
| `.mo`/`.qm` locale catalogs | ❌ no match |
| `DICT_INPUT_SOURCE` in `/opt/dbspace/.avoc.db` | ❌ only a static name dictionary (ATV/DTV/AV/HDMI…) |
| Recent/source table in the DBs | ❌ not found |

**Conclusion:** the card is a **source-list entry built at runtime from the
tuner**, not a string in a file. Removing it in the UI does not stick while the
terrestrial input exists.

**Options, best first:**

1. **Disable the terrestrial tuner** (setup → antenna: none, or clear the
   channel list). No tuner → no source → no card. Simplest and permanent.
2. **Patch the Home app** to filter the card. The Home/menu app is compiled
   (EFL/edje + web app); the tile comes from the source-list service. This needs
   the service's D-Bus API and a bind-mounted replacement — doable but fragile
   across updates, and not done yet.
3. **Rewrite the source label** by editing the source manager's data via a
   bind-mounted file (same fragility as 2).

## 5. Menus and UI

The UI apps (`org.tizen.ignition`, `org.tizen.menu`, `com.samsung.tv.app-selector`)
are web/.NET apps with assets and JSON under `/usr/apps`. Because bind mounts
work, individual files (icons, strings, JSON, JS bundles) can be replaced from
`/opt` at boot.

Caveats:

- Some apps verify their own files at launch; a bad replacement can break that
  app until you reboot without the bind.
- App updates do not overwrite your bind (it is re-applied at boot), but a
  changed upstream layout can make the bind point at nothing.
- Keep every rule in one script with a `--revert`.

## 6. Persistence of debloat changes

Everything here is runtime-only except files in `/opt`. To make it survive
reboots, hook `debloat/boot.sh` into whatever boot mechanism you already use
(see `docs/PERSISTENCE.md` for a T-MSM example). The persistence payload in
`persist/Program.cs` already calls `/opt/debloat/boot.sh` as root if it exists.

**Tizen gotcha:** UEP verifies script *files* at `exec` but **not stdin**. Run
scripts through stdin, never as a path:

```sh
/bin/sh -s -- --hosts < /opt/debloat/apply.sh     # works
sh /opt/debloat/apply.sh                          # blocked: "file is NOT signed"
```

`debloat/boot.sh` does exactly that, and `apply.sh` falls back to the installed
blocklist at `/opt/debloat/blocklist.hosts` because `$0` is `sh` under stdin.

Recommended order at boot:

1. bind-mount the hosts block,
2. stop/disable OTA update units,
3. kill the ad app and the heavy background apps,
4. start long-running agents (e.g. `/opt/ambilight/agent start` if installed).

`debloat/boot.sh` does 1, 3 and 4; it is idempotent.

## 7. Rollback

```sh
debloat/apply.sh --revert     # unmount /etc/hosts, remove /opt/debloat
# app kills need no rollback (apps restart on demand)
# a boot hook: remove its unit/script, reboot
```

## 8. Not possible / not recommended

- Writing to `/` (read-only VDFS) — use bind mounts or `/opt` instead.
- Removing preinstalled apps from `/usr/apps` — they are part of the signed
  rootfs; hiding/killing is safer.
- Replacing `systemd` units in `/usr/lib/systemd` — use `/run/systemd/system`
  (tmpfs) for transient overrides.
- Deleting channel/tuner data blindly — it can put the TV into a setup loop.
