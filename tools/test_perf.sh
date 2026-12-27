#!/bin/bash --noprofile
# perf レーン（案 1〜6）の純粋部分の試験。Motion / PowerSource / SheetCache / HitMask / IdlePause の PURE 部分を抜き出して走らせる
# 引数: [Sources の場所]（既定はこの作業ツリー。古い版で「失敗するはず」を確かめるときに使う）
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:-Sources}"
mkdir -p build/perftest
{ echo "import Foundation; import CoreGraphics; import ImageIO; import UniformTypeIdentifiers"
  for f in Motion PowerSource SheetCache HitMask IdlePause Perch Away MeltypeLink; do
    [ -f "$SRC/$f.swift" ] && awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' "$SRC/$f.swift"
  done
  grep -v '^import ' tools/test_perf.swift; } > build/perftest/main.swift
swiftc -O "$SRC/Lines.swift" build/perftest/main.swift -o build/perftest/test_perf 2>&1 | head -30
build/perftest/test_perf
