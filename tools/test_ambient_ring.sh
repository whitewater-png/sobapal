#!/bin/bash --noprofile
# AmbientRing.swift の PURE 部分（AmbientRingLogic）のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/ambientringtest
{
  echo "import Foundation; import CoreGraphics"
  sed -n '/PURE-BEGIN/,/PURE-END/p' Sources/AmbientRing.swift
  grep -v '^import ' tools/test_ambient_ring.swift
} > build/ambientringtest/main.swift
swiftc -O build/ambientringtest/main.swift -o build/ambientringtest/test_ambient_ring
build/ambientringtest/test_ambient_ring
