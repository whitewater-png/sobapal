#!/bin/bash --noprofile
# 入力欄のそばへ行く（TypeFollow.swift）の純粋部分の試験と、ソースの見張り（アクセシビリティで読む名前が許可リストの中だけ）。
# 引数: [Sources の場所]（既定はこの作業ツリー。わざと壊した版で赤くなるかを見るときに使う）
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:-Sources}"
mkdir -p build/typefollowtest
{ echo "import Foundation; import CoreGraphics"
  for f in TypeFollow Perch Studio; do awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' "$SRC/$f.swift"; done
  grep -v '^import ' tools/test_type_follow.swift; } > build/typefollowtest/main.swift
swiftc -O build/typefollowtest/main.swift -o build/typefollowtest/test_type_follow 2>&1 | head -30
build/typefollowtest/test_type_follow "$SRC"
