#!/bin/bash --noprofile
# Keep.swift（メモキープ）の純粋部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/kp
{ echo "import Foundation"
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Keep.swift
  sed -n '/^struct Keep: Codable/,/^}/p' Sources/Keep.swift
  cat tools/test_keep.swift; } > build/kp/main.swift
swiftc -O build/kp/main.swift -o build/test_keep 2>&1 | head -30
build/test_keep
swiftc -O Sources/Keep.swift tools/test_keep_box.swift -o build/test_keep_box 2>&1 | head -30
build/test_keep_box
