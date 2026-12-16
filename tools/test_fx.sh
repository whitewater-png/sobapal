#!/bin/bash --noprofile
# fx レーン（案 21 ハート・22 マーク・25 音楽で揺れる・26 紙吹雪・27 季節の小物・30 照れ・びっくり）の純粋部分の試験
# 使い方: tools/test_fx.sh [Sources のフォルダ]   （省略時は ./Sources。古い版で「落ちること」を確かめるときに別のフォルダを渡す）
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:-Sources}"
mkdir -p build/fx
{ echo "import Foundation"
  for f in Effects Music Season Faces; do
    if [ -f "$SRC/$f.swift" ]; then awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' "$SRC/$f.swift"; fi
  done
  cat tools/test_fx.swift; } > build/fx/main.swift
swiftc -O "$SRC/Lines.swift" build/fx/main.swift -o build/test_fx 2>&1 | head -40
build/test_fx
