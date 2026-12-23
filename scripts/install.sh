#!/bin/sh
# Installs or updates Gesture in /Applications from the latest GitHub release.
#
#   curl -fsSL https://raw.githubusercontent.com/yekta/gesture/main/scripts/install.sh | sh
#
set -eu

APP="/Applications/Gesture.app"
ZIP_URL="https://github.com/yekta/gesture/releases/latest/download/Gesture.zip"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading Gesture…"
curl -fsSL "$ZIP_URL" -o "$TMP/Gesture.zip"
ditto -x -k "$TMP/Gesture.zip" "$TMP"

killall Gesture 2>/dev/null || true
rm -rf "$APP"
mv "$TMP/Gesture.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

echo "Installed in /Applications. Opening it…"
open "$APP"
