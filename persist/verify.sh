#!/usr/bin/env bash
# Part of SammySaysSudo — AGPL-3.0-only; see LICENSE.
# Verify a no-stick cold boot. Run on the host after unplugging the stick and
# power-cycling the TV.
#
# Required:
#   TV=<tv-ip-or-host>
# Optional:
#   SSH_KEY=~/.ssh/id_ed25519  WAIT=90  EXPECT_NO_STICK=1
set -euo pipefail
cd "$(dirname "$0")"

: "${TV:?set TV to the TV IP/host}"

SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
KNOWN_HOSTS="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}"
WAIT="${WAIT:-90}"
EXPECT_NO_STICK="${EXPECT_NO_STICK:-1}"

SSH=(ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$KNOWN_HOSTS")

note() { printf '==> %s\n' "$*"; }
die()  { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

note "waiting up to ${WAIT}s for root SSH on $TV:22"
ok=0
for _ in $(seq 1 "$WAIT"); do
  if "${SSH[@]}" "root@$TV" 'true' >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
[ "$ok" = 1 ] || die "root SSH did not come up (stick still in? app_onboot? see docs/PERSISTENCE.md troubleshooting)"

remote='echo "ID=$(id -u)"
echo "UPTIME=$(cut -d. -f1 /proc/uptime)"
echo "MEDIA=$(ls -A /opt/media 2>/dev/null | wc -l)"
echo "UNIT=$(systemctl is-active dropbear-persist 2>/dev/null)"
P=$(netstat -lntp 2>/dev/null | awk "/:22 /{print \$7}" | cut -d/ -f1)
echo "PID=$P"
if [ -n "$P" ]; then echo "UIDLINE=$(grep -E "^Uid" /proc/$P/status)"; else echo "UIDLINE="; fi
LOG=$(ls -t /opt/usr/home/owner/apps_rw/*/data/boot_payload.log 2>/dev/null | head -1)
echo "LOG=$LOG"
[ -n "$LOG" ] && tail -n 8 "$LOG"
true'

out="$("${SSH[@]}" "root@$TV" "$remote")" || die "remote checks failed"
printf '%s\n' "$out"

get() { printf '%s\n' "$out" | sed -n "s/^$1=//p" | head -1; }
id="$(get ID)"
media="$(get MEDIA)"
media="$(printf '%s' "$media" | tr -d ' ')"
unit="$(get UNIT)"
uidline="$(get UIDLINE)"

fail=0
[ "$id" = "0" ] || { echo "FAIL: id=$id (expected 0)"; fail=1; }
[ "$unit" = "active" ] || { echo "FAIL: dropbear-persist=$unit (expected active)"; fail=1; }
printf '%s\n' "$uidline" | grep -Eq '0[[:space:]]+0[[:space:]]+0[[:space:]]+0' \
  || { echo "FAIL: dropbear Uid line: $uidline"; fail=1; }
if [ "$EXPECT_NO_STICK" = "1" ] && [ "$media" != "0" ]; then
  echo "FAIL: /opt/media is not empty ($media entries) — stick still inserted?"
  fail=1
fi

[ "$fail" = 0 ] || exit 1
echo "PASS: root on :22 without the stick, real UID 0"
