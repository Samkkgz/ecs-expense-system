#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/ECS Auto Upload.app"
CACHE="$BUILD/module-cache"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$CACHE"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

CLANG_MODULE_CACHE_PATH="$CACHE" \
SWIFT_MODULECACHE_PATH="$CACHE" \
swiftc \
  -swift-version 5 \
  -O \
  -target arm64-apple-macos14.0 \
  -module-cache-path "$CACHE" \
  -framework AppKit \
  -framework Security \
  -framework UserNotifications \
  -framework ServiceManagement \
  -lsqlite3 \
  "$ROOT"/Sources/*.swift \
  -o "$APP/Contents/MacOS/ECSAutoUpload"

codesign \
  --force \
  --deep \
  --sign - \
  --entitlements "$ROOT/ECSAutoUpload.entitlements" \
  "$APP"

plutil -lint "$APP/Contents/Info.plist"
codesign --verify --deep --strict "$APP"
codesign -d --entitlements :- "$APP" 2>/dev/null
echo "built: $APP"
