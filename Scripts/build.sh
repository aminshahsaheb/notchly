#!/bin/bash
# Build Notchly.app into ./build
#   Scripts/build.sh [--universal] [--version X.Y.Z] [--launch]
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=0
LAUNCH=0
VERSION="$(tr -d '[:space:]' < VERSION)"
while [ $# -gt 0 ]; do
  case "$1" in
    --universal) UNIVERSAL=1 ;;
    --launch) LAUNCH=1 ;;
    --version) VERSION="$2"; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

APP="build/Notchly.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "▸ Compiling Notchly ${VERSION}…"
compile() {
  swiftc -O -parse-as-library -swift-version 5 -target "$1-apple-macos14.0" Sources/Notchly/*.swift -o "$2"
}
if [ "$UNIVERSAL" = 1 ]; then
  compile arm64 build/Notchly-arm64
  compile x86_64 build/Notchly-x86_64
  lipo -create build/Notchly-arm64 build/Notchly-x86_64 -output "$APP/Contents/MacOS/Notchly"
  rm build/Notchly-arm64 build/Notchly-x86_64
else
  compile "$(uname -m)" "$APP/Contents/MacOS/Notchly"
fi

if [ -f Resources/icon.png ]; then
  echo "▸ Making the app icon…"
  SET="build/AppIcon.iconset"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/icon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/icon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns" || echo "(icon skipped)"
  rm -rf "$SET"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.notchly.app</string>
<key>CFBundleName</key><string>Notchly</string>
<key>CFBundleDisplayName</key><string>Notchly</string>
<key>CFBundleExecutable</key><string>Notchly</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION}</string>
<key>CFBundleVersion</key><string>${VERSION}</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Notchly reads the artwork and position of what is playing in Music and Spotify, and sends play, pause, next and previous.</string>
</dict></plist>
PLIST

# One stable signing identity (SIGN_IDENTITY, set by the release workflow from secrets) keeps macOS permissions
# alive across updates. Without it the app is signed ad hoc, and every build looks like a new app to macOS.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  if codesign --force --sign "${SIGN_IDENTITY}" ${SIGN_KEYCHAIN:+--keychain "${SIGN_KEYCHAIN}"} "$APP" 2>/dev/null; then
    echo "Signed with ${SIGN_IDENTITY}"
  else
    echo "Could not sign with ${SIGN_IDENTITY}: using an ad hoc signature instead"
    codesign --force --sign - "$APP"
  fi
else
  codesign --force --sign - "$APP"
fi
codesign -d -r- "$APP" 2>&1 | grep "designated" || true
echo "✓ Built $APP"
if [ "$LAUNCH" = 1 ]; then open "$APP"; fi
