#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/ClaudeUsageTouchBar.app"
BIN_NAME="ClaudeUsageTouchBar"

cd "$ROOT"

echo "-> swift build -c release"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$BIN_NAME"
test -f "$BIN_PATH" || { echo "Binary not found at $BIN_PATH"; exit 1; }

echo "-> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH" "$APP/Contents/MacOS/$BIN_NAME"
cp "$ROOT/Sources/ClaudeUsageTouchBar/Resources/Info.plist" "$APP/Contents/Info.plist"

echo "-> ad-hoc signing"
codesign --force --deep --sign - "$APP"

echo "Built $APP"
echo "Run with: open '$APP'"
echo "Or:       '$APP/Contents/MacOS/$BIN_NAME'  (foreground; logs go to ~/Library/Logs/ClaudeUsageTouchBar.log)"
