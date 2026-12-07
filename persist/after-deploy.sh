#!/usr/bin/env bash
# Part of SammySaysSudo — AGPL-3.0-only; see LICENSE.
# Called by NaviTizenOS/scripts/deploy.sh after an app install: the install
# replaces the app's own DLL with the stock one, which also removes the
# persistence payload. This re-stages it so root, dropbear, debloat and the
# ambilight agent survive an app update.
#
# Input (env): TV=<tv-ip>  APP=<tizen.package.id>  [APP_DLL=NaviService.dll]
set -euo pipefail
cd "$(dirname "$0")"
: "${TV:?after-deploy: set TV=<tv-ip>}"
: "${APP:?after-deploy: set APP=<package.id>}"
export TV
APP_ID="$APP" APP_DLL="${APP_DLL:-NaviService.dll}"
export APP_ID APP_DLL
echo "[persist] build payload"
./build.sh
echo "[persist] stage into $APP ($APP_DLL) on $TV"
./stage-host.sh
echo "[persist] done — restart the app or the TV to load the payload"
