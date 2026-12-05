#!/usr/bin/env bash
# build-stick.sh — build a Samsung TV root image for a known profile.
#
#   ./build-stick.sh q800t                 # NikeM/NikeL (Q800T, T-NKMDEUC)
#   ./build-stick.sh tv                    # T-MSM (Q60R/Q70R, Muse.M)
#   ./build-stick.sh q800t /path/key.pub   # custom public key
#
# Output: out/<profile>.img (76 MiB) + SHA-256.
# Requirements: Docker (git is NOT needed — the builder ships with the repo).
set -euo pipefail

PROFILE="${1:-q800t}"
KEY="${2:-$HOME/.ssh/id_ed25519.pub}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUTDIR="$HERE/out"

case "$PROFILE" in
  q800t|tv|frame|frame2002|lab-dropbear) ;;
  *) echo "Unknown profile: $PROFILE (available: q800t, tv, frame, lab-dropbear)"; exit 2 ;;
esac

command -v docker >/dev/null || { echo "MISSING: docker"; exit 1; }
[ -f "$KEY" ] || { echo "MISSING: public key ($KEY) — create one with: ssh-keygen -t ed25519"; exit 1; }

mkdir -p "$OUTDIR"
cp "$KEY" "$OUTDIR/authorized_keys.pub"

echo "[+] profile: $PROFILE   key: $KEY"
docker run --rm \
  -v "$HERE/builder":/src -v "$OUTDIR":/out -w /src debian:bookworm \
  bash -c 'set -e
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
      python3 dosfstools exfatprogs mtools fdisk util-linux qemu-user \
      binutils-arm-none-eabi file >/dev/null
    python3 tools/mk_usb_stick.py --exploit-profile '"$PROFILE"' \
      --authorized-keys /out/authorized_keys.pub \
      --out /out/'"$PROFILE"'.img --force 2>&1 | tail -8'

IMG="$OUTDIR/$PROFILE.img"
echo
echo "DONE: $IMG"
if command -v sha256sum >/dev/null; then sha256sum "$IMG"; else shasum -a 256 "$IMG"; fi
echo
echo "Next:"
echo "  1. write the stick: docs/PORTING.md step 10 / builder/docs/USB-STICK.md"
echo "  2. plug it into the TV"
echo "  3. ssh -i ${KEY%.pub} root@<TV-IP> 'id'"
