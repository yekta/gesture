#!/usr/bin/env bash
# Builds Gesture.app into build/, with the gesture command inside. Needs Xcode 26 or later, for the
# icon.
#
#   scripts/build-app.sh [--open]
#
# VERSION, if set, is the version the app says it is; otherwise scripts/release-version.sh's.
# SIGN_IDENTITY, if set, is the Developer ID certificate the app is signed with, with the hardened
# runtime that notarizing needs; otherwise it is signed ad hoc.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="build/Gesture.app"
VERSION="${VERSION:-$(scripts/release-version.sh 2>/dev/null || echo "$(tr -d '[:space:]' < VERSION).0")}"

echo "▸ Building the app…"
swift build -c release --arch arm64 --arch x86_64
BINARIES="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
# SwiftPM stamps the binary as built with the SDK of its deployment target, and macOS then draws
# it in the old style. Stamping the real SDK gives it the current controls and Liquid Glass.
xcrun vtool -set-build-version macos 14.0 "$(xcrun --sdk macosx --show-sdk-version)" -replace \
    -output "$APP/Contents/MacOS/Gesture" "$BINARIES/GestureApp"
cp "$BINARIES/GestureCLI" "$APP/Contents/Helpers/gesture"

# The Icon Composer icon becomes Assets.car for macOS 26, and AppIcon.icns for the ones before.
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" \
    --platform macosx --target-device mac --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist "$(mktemp)" >/dev/null
test -f "$APP/Contents/Resources/Assets.car" && test -f "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Gesture</string>
    <key>CFBundleDisplayName</key><string>Gesture</string>
    <key>CFBundleExecutable</key><string>Gesture</string>
    <key>CFBundleIdentifier</key><string>com.yekta.Gesture</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>Your gestures can empty the Trash and run AppleScripts, which control other apps.</string>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST

if [ -n "${SIGN_IDENTITY:-}" ]; then
    SIGN=(codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY")
else
    SIGN=(codesign --force --sign -)
fi
"${SIGN[@]}" --identifier com.yekta.Gesture.cli "$APP/Contents/Helpers/gesture"
"${SIGN[@]}" --entitlements Resources/App.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "✓ Built $APP ($VERSION)"
if [ "${1:-}" = "--open" ]; then open "$APP"; fi
