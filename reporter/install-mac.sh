#!/bin/sh
# Run the live reporter in the background on this Mac, now and at every login.
# Usage: BUILDEROS_ROOT=/path/to/workspace reporter/install-mac.sh
set -eu
cd "$(dirname "$0")"
LABEL=cc.craftingtable.builderos-live
# macOS never lets its own /usr/bin/python3 ask for access to Documents in the background.
# Another Python can ask, so name one in BUILDEROS_PYTHON if the report stays empty.
PYTHON=${BUILDEROS_PYTHON:-/usr/bin/python3}
DIR=${BUILDEROS_DIR:-"$HOME/Library/Application Support/BuilderOS"}
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$DIR"
cp live.py team.py watch.py connect.py "$DIR/"
[ -z "${BUILDEROS_ROOT:-}" ] || (cd "$BUILDEROS_ROOT" && pwd) > "$DIR/workspace.txt"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$PYTHON</string><string>$DIR/live.py</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>StandardErrorPath</key><string>$DIR/live.log</string>
</dict></plist>
EOF
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
sleep 1
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "live reporter running"
