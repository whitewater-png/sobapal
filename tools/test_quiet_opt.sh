#!/bin/bash --noprofile
# Sec G: 非表示中の裏タイマー休止 & Quiet 軽量化の純粋部分＋ソース確認
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/quiet_opt
{ echo "import Foundation; import CoreGraphics"
  for f in Quiet TypeFollow Effects; do
    awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' "Sources/$f.swift"
  done
  cat tools/test_quiet_opt.swift; } > build/quiet_opt/main.swift
swiftc -O build/quiet_opt/main.swift -o build/test_quiet_opt 2>&1 | head -40
build/test_quiet_opt Sources
