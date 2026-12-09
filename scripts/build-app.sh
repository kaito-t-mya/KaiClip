#!/bin/bash
# KaiClip.app を組み立てて dist/KaiClip.zip を作る（macOSで実行）
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
ARCH_FLAGS=(--arch arm64 --arch x86_64)

swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

APP="dist/KaiClip.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/KaiClip" "$APP/Contents/MacOS/KaiClip"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" packaging/Info.plist > "$APP/Contents/Info.plist"

# 署名なし配布のため、アドホック署名だけ付ける
codesign --force --deep --sign - "$APP"

(cd dist && ditto -c -k --keepParent KaiClip.app KaiClip.zip)
echo "Built dist/KaiClip.zip (version $VERSION)"
lipo -info "$APP/Contents/MacOS/KaiClip"
