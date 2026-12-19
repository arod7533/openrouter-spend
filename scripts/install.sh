#!/bin/bash
set -euo pipefail

BUNDLE_ID="com.tonyrodriguez.openrouter-spend"
APP_NAME="OpenRouterSpend"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/${BUNDLE_ID}.plist"
APP_PATH="$HOME/Applications/${APP_NAME}.app"
UID_NUM="$(id -u)"

echo "==> Building and installing the app…"
"$ROOT_DIR/scripts/build-app.sh"

if [ ! -d "$APP_PATH" ]; then
    echo "error: app bundle not found at $APP_PATH" >&2
    exit 1
fi

echo "==> Installing LaunchAgent…"
mkdir -p "$LAUNCH_AGENTS_DIR"

# Stop any already-loaded job so bootstrap is clean.
launchctl bootout "gui/${UID_NUM}/${BUNDLE_ID}" 2>/dev/null || true

cat > "$PLIST_PATH" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${BUNDLE_ID}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${APP_PATH}/Contents/MacOS/${APP_NAME}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>LowPriorityIO</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Bootstraping job…"
launchctl bootstrap "gui/${UID_NUM}" "$PLIST_PATH"

echo "==> Installed. Job: ${BUNDLE_ID}"
echo "    Store your key with:"
echo "    ${APP_PATH}/Contents/MacOS/${APP_NAME} --set-key"