#!/bin/bash --noprofile
# Pocket.swift（キャラのポケット）の純粋ロジックテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/pocket
{ echo "import Foundation"
  echo "import CoreGraphics"
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Pocket.swift
  cat tools/test_pocket.swift; } > build/pocket/main.swift
swiftc -O -target arm64-apple-macos13.0 build/pocket/main.swift -o build/test_pocket
build/test_pocket
