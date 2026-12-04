#!/bin/sh
# Root boot hook, started by the persistence payload (see docs/DEBLOAT.md §6
# and docs/PERSISTENCE.md). Tizen UEP checks script files at exec, so every
# run is fed through stdin; apply.sh finds its blocklist in /opt/debloat.
#
# 1) debloat: ad hostnames + heavy background apps
# 2) ambilight agent (optional, if installed at /opt/ambilight/agent)
/bin/sh -s -- --hosts < /opt/debloat/apply.sh >/tmp/debloat_hosts.log 2>&1
/bin/sh -s -- --apps  < /opt/debloat/apply.sh >/tmp/debloat_apps.log 2>&1
[ -x /opt/ambilight/agent ] && /opt/ambilight/agent start >>/tmp/ambilight-boot.log 2>&1
echo "boot $(date) hosts=$(mount | grep -c ' /etc/hosts ') ambilight=$(/opt/ambilight/agent status 2>/dev/null | head -1)" >> /tmp/debloat.log
