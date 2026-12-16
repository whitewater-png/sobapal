#!/bin/bash --noprofile
# WeatherService（天気の取得の流れ・5 秒で諦める・諦めたあとは続けない）の試験。通信は偽物に差し替える（本物には送らない）
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/assist/wtest
cp tools/test_weather.swift build/assist/wtest/main.swift
swiftc -O Sources/Lines.swift Sources/Weather.swift build/assist/wtest/main.swift -o build/assist/wtest/test_weather 2>&1 | head -40
build/assist/wtest/test_weather
