#!/bin/bash --noprofile
# Sobapal（そばパル）for Mac の配布用 ZIP と SHA256SUMS.txt を build/release/ に作る。
# 使い方: ./tools/package_release.sh [シート.webp/.png]
# ※ シートを省略した場合は work/sheet.webp が使われる（build.sh と同じ）
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
OUT_DIR="build/release"
ZIP_NAME="Sobapal-${VERSION}-arm64.zip"
ZIP_PATH="${OUT_DIR}/${ZIP_NAME}"
SUM_PATH="${OUT_DIR}/SHA256SUMS.txt"

echo "==> Building Sobapal v${VERSION}..."
if [ $# -ge 1 ]; then
  bash build.sh "$1"
else
  bash build.sh
fi

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

# ditto で .app の署名・拡張属性を保ったまま ZIP 化
ditto -c -k --sequesterRsrc --keepParent build/deskpet.app "$ZIP_PATH"

(
  cd "$OUT_DIR"
  shasum -a 256 "$ZIP_NAME" > SHA256SUMS.txt
)

echo "OK: $ZIP_PATH ($(du -h "$ZIP_PATH" | awk '{print $1}'))"
cat "$SUM_PATH"
