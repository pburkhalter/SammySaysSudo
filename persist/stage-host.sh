#!/usr/bin/env bash
# Part of SammySaysSudo — AGPL-3.0-only; see LICENSE.
# Stage the persistence extension on a TV that is already rooted with the
# USB stick. Run this on the host; it needs root SSH to the TV.
#
# Required:
#   TV=<tv-ip-or-host> APP=<tizen.package.id>
# Optional:
#   SSH_KEY=~/.ssh/id_ed25519  OWNER=tizenglobalapp
#   DLL=out/NaviService.dll    DRY_RUN=1
#   APP_DLL=NaviService.dll    managed entry point to replace (an existing
#                              app's own DLL name works too, e.g. Foo.dll)
#
# The script copies only files that already exist on the TV itself
# (/bin/bash, /usr/bin/systemd-run, /usr/lib/systemd/libsystemd-shared-*.so).
# It does not embed or download any Samsung files.
set -euo pipefail
cd "$(dirname "$0")"

: "${TV:?set TV to the TV IP/host, e.g. TV=<TV-IP>}"
: "${APP:?set APP to the Tizen package id, e.g. APP=org.example.navi}"

SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
KNOWN_HOSTS="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}"
OWNER="${OWNER:-tizenglobalapp}"
DLL="${DLL:-out/NaviService.dll}"
APP_DLL="${APP_DLL:-NaviService.dll}"
DRY_RUN="${DRY_RUN:-0}"

SSH=(ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$KNOWN_HOSTS")

note() { printf '==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

run_cmd() {
  if [ "$DRY_RUN" = 1 ]; then
    printf 'DRY-RUN ssh %s %s\n' "$TV" "$1"
  else
    "${SSH[@]}" "root@$TV" "$1"
  fi
}

run_script() {
  if [ "$DRY_RUN" = 1 ]; then
    printf 'DRY-RUN ssh %s bash -s <<EOF\n%s\nEOF\n' "$TV" "$1"
  else
    printf '%s\n' "$1" | "${SSH[@]}" "root@$TV" 'bash -s'
  fi
}

# Dropbear/Tizen often has no sftp-server and may have no scp binary either.
# Use ssh + cat for binary-safe transfers.
get_file() {
  if [ "$DRY_RUN" = 1 ]; then
    printf 'DRY-RUN ssh %s cat %s > %s\n' "$TV" "$1" "$2"
  else
    "${SSH[@]}" "root@$TV" "cat '$1'" > "$2"
    [ -s "$2" ] || die "empty download: $1"
  fi
}

put_file() {
  if [ "$DRY_RUN" = 1 ]; then
    printf 'DRY-RUN ssh %s cat > %s < %s\n' "$TV" "$2" "$1"
  else
    "${SSH[@]}" "root@$TV" "cat > '$2'" < "$1"
  fi
}

[ -f "$DLL" ] || die "$DLL missing; run: APP_ID=$APP ./build.sh"
if [ -f out/APP_ID ]; then
  [ "$(cat out/APP_ID)" = "$APP" ] || die "$DLL was built for $(cat out/APP_ID), not $APP; run: APP_ID=$APP ./build.sh"
fi
command -v patchelf >/dev/null || command -v docker >/dev/null || \
  die "need patchelf (brew/apt install patchelf) or docker"

note "checking root SSH to $TV"
if [ "$DRY_RUN" = 1 ]; then
  note "dry-run: skipping the root check"
else
  [ "$(run_cmd 'id -u')" = "0" ] || die "not root on $TV"
fi

note "backing up the app/package DB and installing the root bridge"
run_script "$(cat <<EOS
set -e
APP=$APP
BIN=/opt/usr/apps/\$APP/bin
test -d "\$BIN" || { echo "app not installed: \$BIN" >&2; exit 1; }
command -v sqlite3 >/dev/null
command -v chsmack >/dev/null
APPDLL="$APP_DLL"
[ -f "\$BIN/\$APPDLL.pre-persistence" ] || cp -p "\$BIN/\$APPDLL" "\$BIN/\$APPDLL.pre-persistence"
NI_DLL="\${APPDLL%.dll}.ni.dll"
NI_EXE="\${APPDLL%.dll}.ni.exe"
if [ -f "\$BIN/\$NI_DLL" ]; then mv "\$BIN/\$NI_DLL" "\$BIN/\$NI_DLL.off"; fi
if [ -f "\$BIN/\$NI_EXE" ]; then mv "\$BIN/\$NI_EXE" "\$BIN/\$NI_EXE.off"; fi
echo "target DLL: \$APPDLL (AOT: \$NI_DLL / \$NI_EXE)"
[ -f /opt/dbspace/.pkgmgr_parser.db.bak-persistence ] || cp -p /opt/dbspace/.pkgmgr_parser.db /opt/dbspace/.pkgmgr_parser.db.bak-persistence
cp /bin/bash /opt/.rootsh
chown root:root /opt/.rootsh
chmod 4755 /opt/.rootsh
chsmack -a _ /opt/.rootsh
mkdir -p /opt/systemdbin /opt/systemdlib
cp /usr/lib/systemd/libsystemd-shared-*.so /opt/systemdlib/
echo "staged /opt/.rootsh, /opt/systemdlib"
EOS
)"

note "patching the TV's own systemd-run copy (RUNPATH=/opt/systemdlib)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
if [ "$DRY_RUN" = 1 ]; then
  printf 'DRY-RUN ssh %s cat /usr/bin/systemd-run > %s/systemd-run\n' "$TV" "$tmp"
  printf 'DRY-RUN patchelf --set-rpath /opt/systemdlib %s/systemd-run\n' "$tmp"
  printf 'DRY-RUN ssh %s cat > /opt/systemdbin/systemd-run < %s/systemd-run\n' "$TV" "$tmp"
else
  get_file /usr/bin/systemd-run "$tmp/systemd-run"
  if command -v patchelf >/dev/null; then
    patchelf --set-rpath /opt/systemdlib "$tmp/systemd-run"
  else
    docker run --rm -v "$tmp":/w debian:bookworm sh -c \
      'apt-get update -qq >/dev/null 2>&1 && apt-get install -y -qq patchelf >/dev/null 2>&1 && patchelf --set-rpath /opt/systemdlib /w/systemd-run'
  fi
  put_file "$tmp/systemd-run" /opt/systemdbin/systemd-run
fi
run_cmd 'chmod 755 /opt/systemdbin/systemd-run'

note "installing the payload for $APP (owner $OWNER)"
if [ "$DRY_RUN" = 1 ]; then
  printf 'DRY-RUN ssh %s cat > /opt/usr/apps/%s/bin/%s < %s\n' "$TV" "$APP" "$APP_DLL" "$DLL"
else
  put_file "$DLL" "/opt/usr/apps/$APP/bin/$APP_DLL"
fi
run_cmd "chown $OWNER:root /opt/usr/apps/$APP/bin/$APP_DLL; chmod 755 /opt/usr/apps/$APP/bin/$APP_DLL; chsmack -a 'User::Pkg::$APP::RO' /opt/usr/apps/$APP/bin/$APP_DLL"

note "registering $APP.service for boot"
run_cmd "sqlite3 /opt/dbspace/.pkgmgr_parser.db \"UPDATE package_app_info SET app_onboot='true' WHERE app_id='$APP.service';\""
run_cmd "sqlite3 /opt/dbspace/.pkgmgr_parser.db \"SELECT app_id, app_onboot FROM package_app_info WHERE app_id='$APP.service';\""

cat <<INFO

Staged. Next:
  1. unplug the USB stick
  2. cold boot the TV
  3. TV=$TV ./verify.sh

Rollback: TV=$TV APP=$APP ./rollback.sh
INFO
