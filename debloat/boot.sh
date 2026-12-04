#!/bin/sh
# Runs as root at boot, started by the persistence payload hook
# (see docs/DEBLOAT.md §6). Tizen UEP checks script files at exec, so both
# runs are fed through stdin; the installed blocklist is found by apply.sh.
/bin/sh -s -- --hosts < /opt/debloat/apply.sh >/tmp/debloat_hosts.log 2>&1
/bin/sh -s -- --apps  < /opt/debloat/apply.sh >/tmp/debloat_apps.log 2>&1
echo "boot $(date) hosts=$(mount | grep -c ' /etc/hosts ')" >> /tmp/debloat.log
