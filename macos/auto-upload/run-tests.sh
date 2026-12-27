#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/build/tests"
CACHE="$ROOT/build/module-cache"
mkdir -p "$BUILD" "$CACHE"

CLANG_MODULE_CACHE_PATH="$CACHE" \
SWIFT_MODULECACHE_PATH="$CACHE" \
swiftc \
  -swift-version 5 \
  -target arm64-apple-macos14.0 \
  -module-cache-path "$CACHE" \
  -framework Foundation \
  -lsqlite3 \
  "$ROOT/Sources/UploadSupport.swift" \
  "$ROOT/Sources/BookmarkStore.swift" \
  "$ROOT/Sources/UploadDatabase.swift" \
  "$ROOT/Sources/UploadClient.swift" \
  "$ROOT/Sources/AutoUploadEngine.swift" \
  "$ROOT/Tests/TestMain.swift" \
  -o "$BUILD/ECSAutoUploadTests"

"$BUILD/ECSAutoUploadTests"
