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

# 署名：専用の鍵があればそれで（アップデートしてもアクセシビリティの許可が外れない）、なければアドホック署名
if [ -n "${SIGN_IDENTITY:-}" ]; then
  if codesign --force --deep --keychain "$SIGN_KEYCHAIN" --sign "$SIGN_IDENTITY" "$APP"; then
    echo "Signed with: $SIGN_IDENTITY"
  else
    echo "::warning::専用の鍵で署名できなかったので、アドホック署名にします"
    codesign --force --deep --sign - "$APP"
  fi
else
  echo "::warning::署名用の鍵がないので、アドホック署名にします（アップデートのたびにアクセシビリティの付け直しが必要）"
  codesign --force --deep --sign - "$APP"
fi
echo "Designated requirement:"
codesign -d -r- "$APP" 2>&1 | tail -1

(cd dist && ditto -c -k --keepParent KaiClip.app KaiClip.zip)
echo "Built dist/KaiClip.zip (version $VERSION)"
lipo -info "$APP/Contents/MacOS/KaiClip"
