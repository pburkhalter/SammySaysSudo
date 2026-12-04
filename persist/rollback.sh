#!/usr/bin/env bash
# Part of SammySaysSudo — AGPL-3.0-only; see LICENSE.
# Roll back the persistence extension. Run on the host with root SSH to the TV.
#
# Required:
#   TV=<tv-ip-or-host> APP=<tizen.package.id>
# Optional:
#   SSH_KEY=~/.ssh/id_ed25519  OWNER=tizenglobalapp  DRY_RUN=1
#
# This does NOT stop dropbear-persist: that unit owns the SSH session. It
# disappears on the next power-cycle, and the restored app will not start it.
set -euo pipefail
cd "$(dirname "$0")"

: "${TV:?set TV to the TV IP/host}"
: "${APP:?set APP to the Tizen package id}"

SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
KNOWN_HOSTS="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}"
OWNER="${OWNER:-tizenglobalapp}"
DRY_RUN="${DRY_RUN:-0}"

SSH=(ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$KNOWN_HOSTS")

note() { printf '==> %s\n' "$*"; }

remote="$(cat <<EOS
APP=$APP
BIN=/opt/usr/apps/\$APP/bin
[ "\$(id -u)" = 0 ] || { echo "not root on the TV" >&2; exit 1; }

APP_DLL="${APP_DLL:-NaviService.dll}"
if [ -f "\$BIN/\$APP_DLL.pre-persistence" ]; then
  cp -p "\$BIN/\$APP_DLL.pre-persistence" "\$BIN/\$APP_DLL"
else
  echo "WARN: \$BIN/\$APP_DLL.pre-persistence missing" >&2
fi
for f in "\$BIN/\${APP_DLL%.dll}.ni.dll.off" "\$BIN/\${APP_DLL%.dll}.ni.exe.off"; do
  [ -f "\$f" ] || continue
  mv -f "\$f" "\${f%.off}"
done
for f in "\$BIN/\${APP_DLL}" "\$BIN/\${APP_DLL%.dll}.ni.dll" "\$BIN/\${APP_DLL%.dll}.ni.exe"; do
  [ -f "\$f" ] || continue
  chown $OWNER:root "\$f" 2>/dev/null || true
  chmod 755 "\$f" 2>/dev/null || true
  chsmack -a "User::Pkg::$APP::RO" "\$f" 2>/dev/null || true
done
sqlite3 /opt/dbspace/.pkgmgr_parser.db \\
  "UPDATE package_app_info SET app_onboot='false' WHERE app_id='$APP.service';"
rm -rf /opt/systemdbin /opt/systemdlib
rm -f /opt/.rootsh
sync
echo "rollback staged; app_onboot=false, persistence files removed"
EOS
)"

note "rolling back $APP on $TV"
if [ "$DRY_RUN" = 1 ]; then
  printf 'DRY-RUN ssh %s bash -s <<EOF\n%s\nEOF\n' "$TV" "$remote"
else
  printf '%s\n' "$remote" | "${SSH[@]}" "root@$TV" 'bash -s'
fi

cat <<INFO

Rollback staged. Now power-cycle the TV (this platform has no working
systemctl reboot): the transient dropbear unit and the UEP-off state disappear,
and the original app no longer starts anything at boot.

The USB chain still works if you need to deploy again.
INFO
