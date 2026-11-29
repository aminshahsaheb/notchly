#!/bin/bash
# Package build/Notchly.app into ./dist (zip + dmg).
#   Scripts/package.sh [X.Y.Z]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(tr -d '[:space:]' < VERSION)}"
APP="build/Notchly.app"
[ -d "$APP" ] || { echo "Run Scripts/build.sh first." >&2; exit 1; }

rm -rf dist && mkdir -p dist
ditto -c -k --keepParent "$APP" "dist/Notchly-$VERSION.zip"
cp "dist/Notchly-$VERSION.zip" dist/Notchly.zip     # stable name: .../releases/latest/download/Notchly.zip

STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Notchly" -srcfolder "$STAGE" -ov -format UDZO "dist/Notchly-$VERSION.dmg" >/dev/null
rm -rf "$STAGE"

echo "✓ Packaged:"
ls -lh dist
