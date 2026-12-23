#!/usr/bin/env bash
#
# Builds a universal (Intel + Apple silicon) Conveyor.app and a DMG.
#
# Usage:
#   ./scripts/package.sh              # ad-hoc signed, for local use
#   SIGN_ID="Developer ID Application: You (TEAMID)" ./scripts/package.sh
#
set -euo pipefail

APP_NAME="Conveyor"
CONFIG="release"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT/Resources/Info.plist")"
SIGN_ID="${SIGN_ID:--}"

cd "$ROOT"

echo "▸ Building universal binary (arm64 + x86_64)…"
swift build -c "$CONFIG" --arch arm64 --arch x86_64
BIN_PATH="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"

if [ ! -f "$BIN_PATH" ]; then
    echo "Build produced no binary at $BIN_PATH" >&2
    exit 1
fi

echo "▸ Assembling $APP_NAME.app…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "▸ Architectures: $(lipo -archs "$APP/Contents/MacOS/$APP_NAME")"

echo "▸ Signing with: $SIGN_ID"
if [ "$SIGN_ID" = "-" ]; then
    # Ad-hoc: no identity, no stable permission grant between builds.
    codesign --force --deep --sign - "$APP"
elif [[ "$SIGN_ID" == Developer\ ID* ]]; then
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$APP"
else
    # A local self-signed identity: stable across rebuilds, no notarisation.
    codesign --force --deep --sign "$SIGN_ID" "$APP"
fi

codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | tail -2

echo "▸ Building DMG…"
rm -f "$DIST/$APP_NAME-$VERSION.dmg"
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$APP" \
    -ov -format UDZO \
    "$DIST/$APP_NAME-$VERSION.dmg" >/dev/null

echo "✓ $APP"
echo "✓ $DIST/$APP_NAME-$VERSION.dmg"
