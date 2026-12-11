#!/bin/sh
# Root boot hook, started by the persistence payload (see docs/DEBLOAT.md §6
# and docs/PERSISTENCE.md). Tizen UEP checks script files at exec, so every
# run is fed through stdin; apply.sh finds its blocklist in /opt/debloat.
#
# 1) debloat: ad hostnames + heavy background apps
# 2) dropbear: started by the persistence payload as systemd unit
#    (dropbear-persist.service, Restart=always). Not started here: two starters
#    raced for port 22 and the loser left no SSH behind.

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
