#!/usr/bin/env bash
# Part of SammySaysSudo — AGPL-3.0-only; see LICENSE.
#
# apply.sh — debloat a rooted Tizen TV (ads, heavy background apps).
#
# Run ON THE TV (root shell from the USB stick). Copy the folder to /opt first:
#   ssh root@<TV-IP> 'mkdir -p /opt/debloat'
#   ssh root@<TV-IP> 'cat > /opt/debloat/apply.sh' < debloat/apply.sh
#   ssh root@<TV-IP> 'cat > /opt/debloat/blocklist.hosts' < debloat/blocklist.hosts
#
# IMPORTANT: run it through stdin, not as a file. Tizen's UEP checks script
# files at exec and rejects unsigned ones, but does not check stdin:
#   ssh root@<TV-IP> '/bin/sh -s -- --hosts' < debloat/apply.sh
#
# Modes:
#   apply.sh              block ad hostnames + kill heavy background apps
#   apply.sh --hosts      only the /etc/hosts block
#   apply.sh --apps       only the app kills
#   apply.sh --revert     undo everything (unmount hosts, no app change)
#   apply.sh --status     show current state
#
# Nothing here writes to the read-only root filesystem; the hosts block is a
# bind mount from /opt and disappears on reboot.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# Installed location first: scripts are executed through stdin on Tizen (UEP
# verifies script *files* but not stdin), so $0/$HERE are not reliable.
BLOCK="${DEBLOAT_BLOCK:-/opt/debloat/blocklist.hosts}"
[ -f "$BLOCK" ] || BLOCK="$HERE/blocklist.hosts"
WORK=/opt/debloat
HOSTS="$WORK/hosts"

# Background apps that cost memory and are only needed on demand.
# Adjust to your own usage; these are the heavy ones measured on a 2019 Q60R.
KILL_APPS="com.samsung.tv.coba.advertise com.samsung.tv.csfs org.tizen.ambientapp"
# Add com.samsung.tv.cobalt (YouTube launcher) or org.tizen.netflix-app only if
# you never use them — the launcher restarts them when the app is opened.

die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root"
[ -f "$BLOCK" ] || die "blocklist.hosts not found next to this script ($BLOCK)"

status() {
  echo "hosts mount:   $(mount 2>/dev/null | grep -c ' /etc/hosts ') (1 = blocked)"
  echo "blocklist:     $([ -f "$HOSTS" ] && wc -l < "$HOSTS" || echo 0) lines in $HOSTS"
  echo "ad hosts:      $(getent ahostsv4 samsungads.com 2>/dev/null | head -1 || echo 'no answer')"
  for a in $KILL_APPS; do
    echo "app $a: $(ps -eo args 2>/dev/null | grep -c "[.]$a" || true) process(es)"
  done
}

do_hosts() {
  mkdir -p "$WORK"
  cp "$BLOCK" "$HOSTS"
  if mountpoint -q /etc/hosts 2>/dev/null; then
    umount /etc/hosts || die "cannot unmount previous hosts block"
  fi
  [ -f "$WORK/hosts.orig" ] || cp -p /etc/hosts "$WORK/hosts.orig"
  mount --bind "$HOSTS" /etc/hosts || die "bind mount failed (needs root)"
  echo "[+] /etc/hosts blocked via bind mount"
  getent ahostsv4 samsungads.com | head -1
}

do_apps() {
  for a in $KILL_APPS; do
    app_launcher -k "$a" >/dev/null 2>&1 && echo "[+] killed $a" || true
  done
}

revert() {
  if mountpoint -q /etc/hosts 2>/dev/null; then
    umount /etc/hosts && echo "[+] /etc/hosts restored"
  fi
  rm -rf "$WORK" && echo "[+] removed $WORK"
}

case "${1:-all}" in
  --status) status ;;
  --hosts)  do_hosts ;;
  --apps)   do_apps ;;
  --revert) revert ;;
  all)      do_hosts; do_apps ;;
  *) echo "usage: $0 [--hosts|--apps|--revert|--status]"; exit 2 ;;
esac
