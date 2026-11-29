#!/bin/bash
# Build from source and install (needs Xcode or the Command Line Tools).
#   Scripts/install-from-source.sh
set -euo pipefail
cd "$(dirname "$0")/.."

bash Scripts/build.sh

DEST="/Applications"
[ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }

echo "▸ Installing to ${DEST}…"
pkill -x Notchly 2>/dev/null || true
sleep 0.6
rm -rf "$DEST/Notchly.app"
cp -R build/Notchly.app "$DEST/Notchly.app"
xattr -cr "$DEST/Notchly.app" 2>/dev/null || true
open "$DEST/Notchly.app"
echo "✓ Done. Move your cursor to the notch."
