#!/usr/bin/env bash
# Part of SammySaysSudo — AGPL-3.0-only; see LICENSE.
# Build the boot payload with a generated Config.cs.
#
# Required:
#   APP_ID=<tizen.package.id>
# Optional (defaults are the reference T-MSM 1510.0 addresses):
#   KERN_PHYS=0x40008000 VIDEO_PHYS=0x40679000 STATUS_PHYS=0x40679360
set -euo pipefail
cd "$(dirname "$0")"

: "${APP_ID:?set APP_ID to your Tizen package id, e.g. APP_ID=org.example.navi}"

KERN_PHYS="${KERN_PHYS:-0x40008000}"
VIDEO_PHYS="${VIDEO_PHYS:-0x40679000}"
STATUS_PHYS="${STATUS_PHYS:-0x40679360}"

command -v docker >/dev/null || { echo "docker not found" >&2; exit 1; }

sed \
  -e "s|__APP_ID__|${APP_ID}|g" \
  -e "s|__KERN_PHYS__|${KERN_PHYS}|g" \
  -e "s|__VIDEO_PHYS__|${VIDEO_PHYS}|g" \
  -e "s|__STATUS_PHYS__|${STATUS_PHYS}|g" \
  Config.cs.template > Config.cs

rm -f out/NaviService.dll out/APP_ID
docker run --rm -v "$PWD":/src -w /src \
  mcr.microsoft.com/dotnet/core/sdk:2.1 \
  dotnet build -c Release -o out

test -f out/NaviService.dll
printf '%s\n' "$APP_ID" > out/APP_ID

cat <<INFO

Built out/NaviService.dll
  APP_ID      $APP_ID
  KERN_PHYS   $KERN_PHYS
  VIDEO_PHYS  $VIDEO_PHYS
  STATUS_PHYS $STATUS_PHYS

Next: TV=<ip> APP=$APP_ID ./stage-host.sh
INFO
