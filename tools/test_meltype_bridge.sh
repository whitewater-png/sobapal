#!/bin/bash --noprofile
# Meltype for Mac × Sobapal 連携（MeltypeBridgeLogic.swift）の純粋ロジックテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/mb
{ echo "import Foundation"
  echo "import CoreGraphics"
  grep -v '^import ' Sources/Lines.swift
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Companion.swift
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Chat.swift
  awk '/^struct Keep/,/^}/' Sources/Keep.swift
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Keep.swift
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/InputModeBadge.swift
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/TypeFollow.swift
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/MeltypeBridgeLogic.swift
  cat tools/test_meltype_bridge.swift; } > build/mb/main.swift
swiftc -O build/mb/main.swift -o build/test_meltype_bridge 2>&1 | head -40
build/test_meltype_bridge
