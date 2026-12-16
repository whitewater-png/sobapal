#!/bin/bash
# guard レーン（案 3 の一部・7・8・9・10・12・29）の画面での確認。tools/test_live.sh と同じ型の、毎回別のアプリ ID の確認用アプリ。
# 本物の deskpet.app には触れない（保存先・合図の通り道・ダウンロードフォルダを一時フォルダに差し替える）。
# 確認の中身は tools/test_live_guard.body.swift（アプリの関数を直接動かして require(...) で確かめる）。
# 引数に別の本体を渡せる：tools/test_live_guard.sh tools/test_live_guard_cli.body.swift（実際の --run / --watch-pid / --watch-file の合図で案 8 を確かめる）
set -euo pipefail
cd "$(dirname "$0")/.."
BODY="${1:-tools/test_live_guard.body.swift}"
T=$(mktemp -d "${TMPDIR:-/tmp}/deskpet-check.XXXXXXXX")
B="$T/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"
cp work/sheet.webp assets/lines.json "$B/Resources/"
python3 -I - "$T" "$BODY" <<'PY'
from pathlib import Path
import sys
s = Path('Sources/main.swift').read_text()
body = Path(sys.argv[2]).read_text()
start = s.index('        signals.start();'); end = s.index('\n    }', start)
s = s[:start] + '''        defaults.set(true, forKey:"deskpetWelcomed")
        startDesktop(); refreshAppearance()
        // Timer で動かす（main キューのブロックの中で RunLoop を回すと、別の main キューのブロックが動かないため）
        Timer.scheduledTimer(withTimeInterval:0.4, repeats:false) { [self] _ in
            // DESKPET_TEST_KEEP_GOING=1 なら、落ちても止まらずに最後まで走る（わざと壊す確認で、どの確認が落ちるかを全部見るため）
            let keepGoing = ProcessInfo.processInfo.environment["DESKPET_TEST_KEEP_GOING"] == "1"
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); if !keepGoing { exit(1) } } else { print("OK",name) } }
            func wait(_ s:Double) { RunLoop.current.run(until:Date().addingTimeInterval(s)) }
''' + body + '''
        }''' + s[end:]
Path(sys.argv[1], 'main.swift').write_text('import SwiftUI\n' + s)
PY
mkdir -p build
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$B/MacOS/deskpet"
mkdir -p "$T/support" "$T/cache" "$T/downloads"
export DESKPET_SUPPORT_DIR="$T/support" DESKPET_CACHE_DIR="$T/cache" DESKPET_DOWNLOADS_DIR="$T/downloads" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
codesign --force --sign - "$T/Probe.app"
"$B/MacOS/deskpet"
