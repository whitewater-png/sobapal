#!/bin/bash
# fx レーン（案 21・22・26・27・25・30）の画面での確認。tools/test_live.sh と同じ型の、毎回別のアプリ ID の確認用アプリ。
# 本物の deskpet.app には触れない（保存先・合図の通り道を一時フォルダに差し替える）。
# 確認の中身は tools/test_live_fx.common.swift（道具）＋ tools/test_live_fx.body.swift（案 21・26・22・27）／ tools/test_live_fx.b.swift（案 25・30）。
# 1 回 20 秒以内に収めるため 2 つに分けてある：tools/test_live_fx.sh と tools/test_live_fx.sh tools/test_live_fx.b.swift
# 画像は build/live-fx-*.png。16 コマの絵で確かめるとき: FX_SHEET=work/sheet16.webp FX_TAG=16 tools/test_live_fx.sh
# 「待つ」は main キューのブロックの中で RunLoop を回さず、step(秒) { ... } の列で進める（入れ子のループは SpriteKit の描画を止めるため）
set -euo pipefail
cd "$(dirname "$0")/.."
BODY="${1:-tools/test_live_fx.body.swift}"
SHEET="${FX_SHEET:-work/sheet.webp}"
T=$(mktemp -d "${TMPDIR:-/tmp}/deskpet-check.XXXXXXXX")
B="$T/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"
cp "$SHEET" "$B/Resources/sheet.webp"
cp assets/lines.json "$B/Resources/"
python3 -I - "$T" "$BODY" <<'PY'
from pathlib import Path
import sys
s = Path('Sources/main.swift').read_text()
body = Path('tools/test_live_fx.common.swift').read_text() + Path(sys.argv[2]).read_text()
start = s.index('        signals.start();'); end = s.index('\n    }', start)
s = s[:start] + '''        defaults.set(true, forKey:"deskpetWelcomed")
        signals.start()
        startDesktop(); refreshAppearance()
        // Timer で動かす（main キューのブロックの中で RunLoop を回すと、別の main キューのブロックが動かないため）
        Timer.scheduledTimer(withTimeInterval:0.6, repeats:false) { [self] _ in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            var queue: [(Double, () -> Void)] = []
            func step(_ delay:Double, _ f: @escaping () -> Void) { queue.append((delay, f)) }
            func runQueue() {
                guard !queue.isEmpty else { return }
                let (d, f) = queue.removeFirst()
                DispatchQueue.main.asyncAfter(deadline: .now() + d) { f(); runQueue() }
            }
''' + body + '''
            runQueue()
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
