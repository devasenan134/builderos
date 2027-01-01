#!/bin/sh
# Build both apps, publish them as a GitHub release (where the apps look for updates),
# and, when BUILDEROS_HOST and BUILDEROS_REMOTE are set, copy them to your server's download page.
# Usage: scripts/publish.sh "what changed"
set -eu
cd "$(dirname "$0")/.."
ROOT=$PWD
NOTES=${1:?say what changed, e.g. scripts/publish.sh "Faster board"}
ENV_FILE="$HOME/.config/builderos/publish.env"
[ -f "$ENV_FILE" ] && . "$ENV_FILE"
HOST=${BUILDEROS_HOST:-}
REMOTE=${BUILDEROS_REMOTE:-}
OUT=$ROOT/build/publish
rm -rf "$OUT" && mkdir -p "$OUT"

MAC_V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" macos/Resources/Info.plist)
AND_V=$(sed -n 's/.*versionName = "\(.*\)".*/\1/p' android/app/build.gradle.kts)
[ "$MAC_V" = "$AND_V" ] || { echo "versions differ: Mac $MAC_V, Android $AND_V" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "commit your changes first" >&2; exit 1; }
if gh release view "v$MAC_V" >/dev/null 2>&1; then echo "v$MAC_V is already released; raise the version" >&2; exit 1; fi

# Mac
(cd macos && swift test >/dev/null && scripts/build-app.sh --zip >/dev/null)
cp "macos/build/BuilderOS-$MAC_V-mac.zip" "$OUT/"

# Android (release signing from ~/.gradle/gradle.properties)
(cd android && ./gradlew -q testDebugUnitTest assembleRelease)
AND_CODE=$(sed -n 's/.*versionCode = \([0-9]*\).*/\1/p' android/app/build.gradle.kts)
cp android/app/build/outputs/apk/release/app-release.apk "$OUT/BuilderOS-$AND_V.apk"

sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
cat > "$OUT/releases.json" <<EOF
{
  "macos": {"version": "$MAC_V", "file": "BuilderOS-$MAC_V-mac.zip", "sha256": "$(sha "$OUT/BuilderOS-$MAC_V-mac.zip")"},
  "android": {"version": "$AND_V", "code": $AND_CODE, "file": "BuilderOS-$AND_V.apk", "sha256": "$(sha "$OUT/BuilderOS-$AND_V.apk")"}
}
EOF

git push -q origin HEAD
gh release create "v$MAC_V" "$OUT"/*.zip "$OUT"/*.apk --target "$(git rev-parse HEAD)" --title "BuilderOS $MAC_V" --notes "$NOTES"

if [ -z "$HOST" ] || [ -z "$REMOTE" ]; then echo "published $MAC_V (Android code $AND_CODE)"; exit 0; fi

# Upload files first, releases.json last, so clients never see a manifest without its file.
scp -q "$OUT"/*.zip "$OUT"/*.apk "$HOST:$REMOTE/"
scp -q "$OUT/releases.json" "$HOST:$REMOTE/releases.json.new"
ssh -o BatchMode=yes "$HOST" "cd $REMOTE && mv releases.json.new releases.json && ls -la"
echo "published $MAC_V (Android code $AND_CODE)"
