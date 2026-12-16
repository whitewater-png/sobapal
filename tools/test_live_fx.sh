#!/bin/bash
# fx レーン（案 21・22・25・26・27・30）の画面での確認。tools/test_live.sh と同じ型の、毎回別のアプリ ID の確認用アプリ。
# 本物の deskpet.app には触れない（保存先・合図の通り道を一時フォルダに差し替える）。
# 確認の中身は tools/test_live_fx.common.swift（道具）＋ tools/test_live_fx.body.swift（案 21・26・22・27）／ tools/test_live_fx.b.swift（案 25・30・設定カード・合流で壊れやすい 2 点）。
# 引数なし：2 つの本体（body と b）を、1 回ビルドして 1 つずつ別のアプリ ID・別の保存先で走らせる（gate はこれ）。1 本ごとに 20 秒以内
# 引数あり：その本体だけ（例: tools/test_live_fx.sh tools/test_live_fx.b.swift）
# 画像は build/live-fx-*.png。16 コマの絵で確かめるとき: FX_SHEET=work/sheet16.webp FX_TAG=16 tools/test_live_fx.sh
# 「待つ」は main キューのブロックの中で RunLoop を回さず、step(秒) { ... } の列で進める（入れ子のループは SpriteKit の描画を止めるため）
set -euo pipefail
cd "$(dirname "$0")/.."
if [ $# -gt 0 ]; then BODIES=("$@"); else BODIES=(tools/test_live_fx.body.swift tools/test_live_fx.b.swift); fi
SHEET="${FX_SHEET:-work/sheet.webp}"
T=$(mktemp -d "${TMPDIR:-/tmp}/deskpet-check.XXXXXXXX")
python3 -I - "$T" "${BODIES[@]}" <<'PY'
from pathlib import Path
import sys
s = Path('Sources/main.swift').read_text()
common = Path('tools/test_live_fx.common.swift').read_text()
# 本体は FX_BODY（0 から数えた番号）のものだけを動かす。1 回のビルドで全部を持つ
bodies = ''.join('        if fxBody == "%d" {\n%s\n        }\n' % (i, Path(p).read_text()) for i, p in enumerate(sys.argv[2:]))
body = common + bodies
start = s.index('        signals.start();'); end = s.index('\n    }', start)
s = s[:start] + '''        defaults.set(true, forKey:"deskpetWelcomed")
        signals.start()
        startDesktop(); refreshAppearance()
        let fxBody = ProcessInfo.processInfo.environment["FX_BODY"] ?? "0"
        // Timer で動かす（main キューのブロックの中で RunLoop を回すと、別の main キューのブロックが動かないため）
        Timer.scheduledTimer(withTimeInterval:0.6, repeats:false) { [self] _ in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            typealias Job = (@escaping () -> Void) -> Void
            var queue: [(Double, Job)] = []
            func step(_ delay:Double, _ f: @escaping () -> Void) { queue.append((delay, { done in f(); done() })) }
            /// cond が true になるまで 0.05 秒おきに見て（最大 maxSec 秒）、f(間に合ったか) を呼ぶ。機器が忙しくてタイマーが遅れても、期限までは待つ（R3）
            func stepWait(_ maxSec:Double, _ cond: @escaping () -> Bool, _ f: @escaping (Bool) -> Void) {
                queue.append((0, { done in
                    let end = Date().addingTimeInterval(maxSec)
                    func poll() { if cond() || Date() >= end { f(cond()); done() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() } } }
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
rc=0
for i in "${!BODIES[@]}"; do
  R="$T/run$i"; B="$R/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources" "$R/support" "$R/cache" "$R/downloads"
  cp Resources/Info.plist "$B/Info.plist"
  plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"      # 本体ごとに別のアプリ ID（設定を持ち越さない）
  cp "$SHEET" "$B/Resources/sheet.webp"
  cp assets/lines.json "$B/Resources/"
  cp "$T/deskpet-bin" "$B/MacOS/deskpet"
  export DESKPET_SUPPORT_DIR="$R/support" DESKPET_CACHE_DIR="$R/cache" DESKPET_DOWNLOADS_DIR="$R/downloads" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
  codesign --force --sign - "$R/Probe.app"
  echo "===== 確認 $((i + 1))/${#BODIES[@]}：${BODIES[$i]}"
  FX_BODY="$i" "$B/MacOS/deskpet" || rc=$?
done
exit $rc
