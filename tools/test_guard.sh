#!/bin/bash --noprofile
# guard レーン（案 3 の一部・7・8・9・10・12・29）の純粋部分の試験
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/wkg
{ echo "import Foundation; import CoreGraphics"
  for f in Studio Quiet Call AutoWatch Awake DiskGuard Net Charger Downloads; do
    [ -f Sources/$f.swift ] && awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/$f.swift
  done
  cat tools/test_guard.swift; } > build/wkg/main.swift
swiftc -O Sources/Lines.swift build/wkg/main.swift -o build/test_guard 2>&1 | head -40
build/test_guard
