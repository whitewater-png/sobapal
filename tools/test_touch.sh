#!/bin/bash --noprofile
# touch レーン（案 16・19・24・23）の純粋部分の試験。各ファイルの PURE-BEGIN〜PURE-END を抜き出して一緒にビルドする
# 引数: [Sources の場所]（既定はこの作業ツリー。古い版で「失敗するはず」を確かめるときに使う）
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:-Sources}"
mkdir -p build/touchtest
{ echo "import Foundation; import CoreGraphics"
  for f in Keep Stats KeyCount TextDrop Hover Toss Peek; do
    [ -f "$SRC/$f.swift" ] && awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' "$SRC/$f.swift"
  done
  sed -n '/^struct Keep: Codable/,/^}/p' "$SRC/Keep.swift"
  grep -v '^import ' tools/test_touch.swift; } > build/touchtest/main.swift
swiftc -O "$SRC/Lines.swift" build/touchtest/main.swift -o build/touchtest/test_touch 2>&1 | head -30
build/touchtest/test_touch
