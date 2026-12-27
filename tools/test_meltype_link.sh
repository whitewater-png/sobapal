#!/bin/bash --noprofile
# Meltype と一緒に動く（MeltypeLink.swift）の純粋部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/ml
{ echo "import Foundation"
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/MeltypeLink.swift
  cat tools/test_meltype_link.swift; } > build/ml/main.swift
swiftc -O build/ml/main.swift -o build/test_meltype_link 2>&1 | head -30
build/test_meltype_link
