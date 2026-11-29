#!/bin/bash
# Install the latest Notchly release (no Xcode needed).
#   curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/notchly/main/Scripts/install.sh | bash
set -euo pipefail

REPO="aminshahsaheb/notchly"
fail() { echo "✗ $1" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "Notchly is for macOS."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Notchly needs macOS 14 or newer."

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "▸ Downloading the latest Notchly…"
curl -fL --progress-bar "https://github.com/$REPO/releases/latest/download/Notchly.zip" -o "$TMP/Notchly.zip" \
  || fail "Couldn't download the release. Is there one yet?"
ditto -x -k "$TMP/Notchly.zip" "$TMP"
[ -d "$TMP/Notchly.app" ] || fail "The download didn't contain Notchly.app."

DEST="/Applications"
[ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }

echo "▸ Installing to ${DEST}…"
pkill -x Notchly 2>/dev/null || true
sleep 0.6
rm -rf "$DEST/Notchly.app"
cp -R "$TMP/Notchly.app" "$DEST/Notchly.app"
xattr -cr "$DEST/Notchly.app" 2>/dev/null || true

open "$DEST/Notchly.app"
echo "✓ Notchly is installed. Move your cursor to the notch."
