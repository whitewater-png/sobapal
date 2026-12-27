#!/bin/bash --noprofile
# 入力モード表示（InputModeBadge.swift）の純粋部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/im
{ echo "import Foundation"
  echo "import CoreGraphics"
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/InputModeBadge.swift
  cat tools/test_input_mode.swift; } > build/im/main.swift
swiftc -O build/im/main.swift -o build/test_input_mode 2>&1 | head -30
build/test_input_mode
