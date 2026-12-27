#!/bin/bash --noprofile
# LocalOCR.swift（ローカル OCR）の純粋部分および Vision OCR テスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/ocr
{ echo "import Foundation"
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/LocalOCR.swift
  cat tools/test_local_ocr.swift; } > build/ocr/main.swift
swiftc -O build/ocr/main.swift -o build/test_local_ocr 2>&1 | head -30
build/test_local_ocr
