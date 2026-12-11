#!/bin/sh
# Root boot hook, started by the persistence payload (see docs/DEBLOAT.md §6
# and docs/PERSISTENCE.md). Tizen UEP checks script files at exec, so every
# run is fed through stdin; apply.sh finds its blocklist in /opt/debloat.
#
# 1) debloat: ad hostnames + heavy background apps
# 2) dropbear: root SSH at every boot, without the stick. The stick stage
#    installs the binary and keys into /opt (rw, persistent); this hook runs
#    as root through the SUID .rootsh copy.
start_dropbear() {
  [ -x /opt/bin/dropbearmulti ] || return 0
  ps 2>/dev/null | grep -q "[d]ropbearmulti dropbear" && return 0
  set -- -p 0.0.0.0:22 -s
  [ -s /opt/etc/dropbear/dropbear_host_ed25519 ] && set -- "$@" -r /opt/etc/dropbear/dropbear_host_ed25519
  [ -s /opt/etc/dropbear/dropbear_host_rsa ] && set -- "$@" -r /opt/etc/dropbear/dropbear_host_rsa
  /opt/bin/dropbearmulti dropbear "$@" >>/tmp/dropbear-boot.log 2>&1
  echo "dropbear started $(date)" >> /tmp/dropbear-boot.log
}
start_dropbear

# 3) ambilight agents: the TV frame always, the cabinet strip if configured.
# The hook itself runs in a transient systemd unit; a plain child would be
# killed with its cgroup when the script ends, so each instance starts in its
# own scope.
start_agent() {
  [ -x /opt/ambilight/agent ] || return 0
  [ -f "$1" ] || return 0
  if [ -x /opt/systemdbin/systemd-run ]; then
    /opt/systemdbin/systemd-run --scope --uid=0 --quiet /opt/ambilight/agent start -c "$1" >>/tmp/ambilight-boot.log 2>&1
  else
    /opt/ambilight/agent start -c "$1" >>/tmp/ambilight-boot.log 2>&1
  fi
}
# One process drives every strip ([strip2]..[strip4] live in this config).
start_agent /opt/ambilight/config.toml
/bin/sh -s -- --hosts < /opt/debloat/apply.sh >/tmp/debloat_hosts.log 2>&1
/bin/sh -s -- --apps  < /opt/debloat/apply.sh >/tmp/debloat_apps.log 2>&1
echo "boot $(date) hosts=$(mount | grep -c ' /etc/hosts ') ambilight=$(/opt/ambilight/agent status 2>/dev/null | head -1)" >> /tmp/debloat.log
