#!/bin/bash
# touch 担当（案 16・19・24・23 と perf-1）の画面での確認。別のアプリ ID の確認用アプリを作って、アプリの関数から直接動かす（tools/test_live.sh と同じ作り）。
# 本物の設定・データ・合図・ショートカットには触れない（DESKPET_SUPPORT_DIR / DESKPET_CACHE_DIR / DESKPET_SIGNAL_NAME を別にして、ショートカットは登録しない）。
# 実際のマウスは動かさない（マウス位置・時刻は関数に与える）。確かめる中身は tools/live_touch_body.swift
# 使い方: bash --noprofile tools/test_live_touch.sh        （画像は build/live-touch-*.png）
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/deskpet-check.XXXXXXXX")
B="$T/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"
cp "${TOUCH_SHEET:-work/sheet.webp}" "$B/Resources/sheet.webp"; cp assets/lines.json "$B/Resources/"
python3 -I - "$T" <<'PY'
from pathlib import Path
import sys
s=Path('Sources/main.swift').read_text()
body=Path('tools/live_touch_body.swift').read_text()
start=s.index('        signals.start();');end=s.index('\n    }',start)
head='''        defaults.set(true, forKey:"deskpetWelcomed")
        startDesktop(); refreshAppearance()
        Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { [self] _ in         // main キューのブロックの中で待つと他の main のブロックが動かないので、Timer から始める
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
'''
tail='''
            print("OK live touch"); exit(0)
        }'''
s=s[:start]+head+body+tail+s[end:]
Path(sys.argv[1],'main.swift').write_text('import SwiftUI\n'+s)
PY
mkdir -p build
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$B/MacOS/deskpet"
mkdir -p "$T/support" "$T/cache"
export DESKPET_SUPPORT_DIR="$T/support" DESKPET_CACHE_DIR="$T/cache" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
codesign --force --sign - "$T/Probe.app"
"$B/MacOS/deskpet"
