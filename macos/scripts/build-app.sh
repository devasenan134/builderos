#!/bin/sh
# Build BuilderOS.app (release) into build/. Usage: scripts/build-app.sh [--zip]
set -eu
cd "$(dirname "$0")/.."
swift build -c release 2>&1 | tail -3
BIN="$(swift build -c release --show-bin-path)/BuilderOS"
APP=build/BuilderOS.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BuilderOS"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --deep --sign - "$APP"
echo "built $APP"
if [ "${1:-}" = "--zip" ]; then
  V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
  (cd build && rm -f "BuilderOS-$V-mac.zip" && ditto -c -k --keepParent BuilderOS.app "BuilderOS-$V-mac.zip")
  echo "zipped build/BuilderOS-$V-mac.zip"
fi
