#!/bin/bash
# 仕上げ（polish）の画面での確認。tools/test_live_fx.sh と同じ型の、毎回別のアプリ ID の確認用アプリ。
# 本物の deskpet.app には触れない（保存先・ダウンロード・合図の通り道を一時フォルダに差し替える）。
# 確認の中身は tools/test_live_polish.body.swift（S1 休憩の声かけの預かり・R1 など）。1 回 20 秒以内
# 画面が眠っている・窓が隠れているときに描画に頼る確認は「SKIP」と出して飛ばす（無理に起こさない）
# 「待つ」は main キューのブロックの中で RunLoop を回さず、step / stepWait の列で進める
set -euo pipefail
cd "$(dirname "$0")/.."
SHEET="${POLISH_SHEET:-work/sheet.webp}"
T=$(mktemp -d "${TMPDIR:-/tmp}/deskpet-check.XXXXXXXX")
python3 -I - "$T" tools/test_live_polish.body.swift <<'PY'
from pathlib import Path
import sys
s = Path('Sources/main.swift').read_text()
body = Path(sys.argv[2]).read_text()
start = s.index('        signals.start();'); end = s.index('\n    }', start)
s = s[:start] + '''        defaults.set(true, forKey:"deskpetWelcomed")
        signals.start()
        startDesktop(); refreshAppearance()
        // Timer で動かす（main キューのブロックの中で RunLoop を回すと、別の main キューのブロックが動かないため）
        Timer.scheduledTimer(withTimeInterval:0.6, repeats:false) { [self] _ in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            typealias Job = (@escaping () -> Void) -> Void
            var queue: [(Double, Job)] = []
            func step(_ delay:Double, _ f: @escaping () -> Void) { queue.append((delay, { done in f(); done() })) }
            /// cond が true になるまで 0.1 秒おきに見て（最大 maxSec 秒）、f(間に合ったか) を呼ぶ。画面が眠っていてタイマーが遅れても、期限までは待つ
            func stepWait(_ maxSec:Double, _ cond: @escaping () -> Bool, _ f: @escaping (Bool) -> Void) {
                queue.append((0, { done in
                    let end = Date().addingTimeInterval(maxSec)
                    func poll() { if cond() || Date() >= end { f(cond()); done() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { poll() } } }
                    poll()
                }))
            }
            func runQueue() {
                guard !queue.isEmpty else { return }
                let (d, f) = queue.removeFirst()
                DispatchQueue.main.asyncAfter(deadline: .now() + d) { f { runQueue() } }
            }
''' + body + '''
            runQueue()
        }''' + s[end:]
Path(sys.argv[1], 'main.swift').write_text('import SwiftUI\n' + s)
PY
mkdir -p build
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$T/deskpet-bin"
R="$T/run"; B="$R/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources" "$R/support" "$R/cache" "$R/downloads"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"      # 別のアプリ ID（設定を持ち越さない）
cp "$SHEET" "$B/Resources/sheet.webp"
cp assets/lines.json "$B/Resources/"
cp "$T/deskpet-bin" "$B/MacOS/deskpet"
export DESKPET_SUPPORT_DIR="$R/support" DESKPET_CACHE_DIR="$R/cache" DESKPET_DOWNLOADS_DIR="$R/downloads" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
codesign --force --sign - "$R/Probe.app"
"$B/MacOS/deskpet"
