#!/bin/bash
# perf レーン（案 1〜6）の画面側の確認。毎回別のアプリ ID の確認用アプリで、アプリの関数を直接動かして require で確かめる。
# 本物の deskpet.app は起動しない。データの置き場は一時フォルダ。20 秒以内に終わる。
# 環境変数 PERF_BENCH_ONLY=1: 設定の読み直しの確認は飛ばし、1 フレームあたりの時間だけ測る（古い版との比較用）
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/deskpet-perf.XXXXXXXX")
B="$T/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"
SHEET="${PERF_SHEET:-work/sheet.webp}"
cp "$SHEET" "$B/Resources/sheet.webp"; cp assets/lines.json "$B/Resources/"
python3 - "$T" <<'PY'
from pathlib import Path
import os, sys
s = Path('Sources/main.swift').read_text()
bench_only = os.environ.get('PERF_BENCH_ONLY') == '1'
start = s.index('        signals.start();'); end = s.index('\n    }', start)
common = r'''
        defaults.set(true, forKey:"deskpetWelcomed")
        startDesktop(); refreshAppearance()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
            let model = studio.model
'''
bench = r'''
            // 1 フレーム分の処理（frame()）を scene.update から直接 3000 回。画面がスリープしていても測れる
            for _ in 0..<300 { scene.update(CACurrentMediaTime()) }                         // 温めておく
            let c0 = clock(), w0 = ProcessInfo.processInfo.systemUptime
            for _ in 0..<3000 { scene.update(CACurrentMediaTime()) }
            let cpu = Double(clock() - c0) / Double(CLOCKS_PER_SEC), wall = ProcessInfo.processInfo.systemUptime - w0
            print(String(format: "BENCH frame() 1 回あたり CPU %.2f µs / 実時間 %.2f µs（3000 回）", cpu / 3000 * 1e6, wall / 3000 * 1e6))
'''
checks = r'''
            // ---- 案 1 描くたびの設定の読み直しをやめる ----
            model.set("petScale",1.4); model.set("petOpacity",0.75)
            require(petSize.height == 210 && abs(panel.alphaValue-0.75)<0.01,"live appearance")
            model.set("petScale",1.0); model.set("petOpacity",1.0)
            // 設定画面で値を変えたら、次の 1 フレームを待たずに値へ反映される
            model.set("petStill", true);  require(mo.reduced && scene.still, "still 反映（設定画面→すぐ）")
            model.set("petStill", false); require(!mo.reduced && !scene.still, "still 解除")
            model.set("petPass", true);   require(mo.pass, "pass 反映")
            model.set("petPass", false);  require(!mo.pass, "pass 解除")
            model.set("petEco", false);   require(!mo.eco, "eco オフ")
            model.set("petEco", true)
            // 設定画面を通さず UserDefaults へ直接書かれても、次のフレームで読み直す（メニューの切り替え・defaults write）
            defaults.set(false, forKey: "gaze")
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            require(!gazeOn, "gaze を直接書いても反映")
            gazeOn = true; require(gazeOn && defaults.bool(forKey: "gaze"), "gazeOn の代入は値と保存の両方")
            // 描くたびの読み取りが速いこと：旧方式（毎回 UserDefaults・ProcessInfo・NSWorkspace を読む）と値で持つ方式を比べる
            func bestOf(_ f: () -> Bool) -> Double {
                var best = Double.infinity
                for _ in 0..<5 { let t0 = ProcessInfo.processInfo.systemUptime; var n = 0; for _ in 0..<20000 { if f() { n += 1 } }
                                  best = min(best, (ProcessInfo.processInfo.systemUptime - t0) / 20000 * 1e6); if n < 0 { print(n) } }
                return best
            }
            let oldWay = bestOf { MotionPure.ecoActive(setting: self.defaults.object(forKey: "petEco") as? Bool ?? true,
                                                       lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                                       thermalHigh: ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
                                 || MotionPure.reduced(still: self.defaults.object(forKey: "petStill") as? Bool ?? false, system: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }
            let newWay = bestOf { self.mo.eco || self.mo.reduced }
            print(String(format: "READ eco+reduced の読み取り 旧 %.3f µs → 新 %.3f µs", oldWay, newWay))
            require(newWay < oldWay, "値で持つ方が速い")

            // ---- 案 6 電池のときも省エネ ----
            model.set("petEco", true); model.set("petEcoBattery", true)
            mo.onBattery = false
            require(!mo.eco && view.preferredFramesPerSecond == 20, "電源につながっている：描く回数 20")
            mo.onBattery = true
            require(mo.eco && view.preferredFramesPerSecond == 15, "電池：省エネで描く回数 15（電池のときも省エネがオン）")
            model.set("petEcoBattery", false)
            require(!mo.eco && view.preferredFramesPerSecond == 20, "電池でも、電池のときも省エネをオフにすれば 20")
            model.set("petEcoBattery", true)
            require(mo.eco && view.preferredFramesPerSecond == 15, "電池のときも省エネをオンに戻すと 15")
            model.set("petEco", false)
            require(!mo.eco && view.preferredFramesPerSecond == 20, "省エネ（自動）オフなら電池でも 20")
            model.set("petEco", true); mo.onBattery = false
            require(!mo.eco && view.preferredFramesPerSecond == 20, "電源に戻すと 20")
            print("POWER この Mac の電源:", PowerWatch.read() ? "電池" : "電源につながっている（または電池なし）")
            require(StudioPrefs.defaultValues["petEcoBattery"] as? Bool == true, "petEcoBattery の既定は true")

            // ---- 案 3 の一部 タイマーの「ずれてよい幅」 ----
            let t1 = every(1) {}, t2 = every(0.1) {}, t3 = every(5) {}, t4 = every(60) {}
            print("TOL every(1)=\(t1.tolerance) every(0.1)=\(t2.tolerance) every(5)=\(t3.tolerance) every(60)=\(t4.tolerance)")
            require(abs(t1.tolerance - 0.1) < 1e-9 && abs(t2.tolerance - 0.02) < 1e-9 && abs(t3.tolerance - 0.5) < 1e-9 && abs(t4.tolerance - 6) < 1e-9, "every の tolerance = max(0.02, 秒×0.1)")
            for t in [t1, t2, t3, t4] { t.invalidate() }
            // ポモドーロの秒表示：ずれてよい幅を付けても、表示は本当の残り時間と 1 秒以上ずれない
            model.set("workMinutes", 25)
            pomodoro.begin()
            let t0 = Date()
            var worst = 0.0
            while Date().timeIntervalSince(t0) < 3.3 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
                let text = item.button?.attributedTitle.string.trimmingCharacters(in: .whitespaces) ?? ""
                let parts = text.split(separator: ":").compactMap { Double($0) }
                if parts.count == 2 { let shown = parts[0] * 60 + parts[1]; let truth = pomodoro.plan.work - Date().timeIntervalSince(t0)
                                       worst = max(worst, abs(shown - truth)) }
            }
            pomodoro.stop()
            print(String(format: "POMO 表示と本当の残りの最大のずれ %.2f 秒", worst))
            require(worst < 1.6, "ポモドーロの表示のずれが 1.6 秒未満")

            // ---- 画像（設定の「表示」ページ。省エネの説明と新しいトグル）----
            model.page = .display
            let host = NSHostingView(rootView:StudioView(m:model))
            host.frame = NSRect(x:0,y:0,width:780,height:760)
            let w = NSWindow(contentRect:host.frame,styleMask:.borderless,backing:.buffered,defer:false)
            w.contentView = host
            RunLoop.current.run(until:Date().addingTimeInterval(0.15))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { exit(2) }
            host.cacheDisplay(in:host.bounds,to:rep)
            guard let data = rep.representation(using:.png,properties:[:]), data.count > 10000 else { exit(3) }
            try! data.write(to:URL(fileURLWithPath:"build/live-perf-display.png"))
            require(true, "画像 build/live-perf-display.png")
'''
tail = r'''
            print("OK live-perf", frameCount); exit(0)
        }'''
body = common + (bench if bench_only else checks + bench) + tail
s = s[:start] + body + s[end:]
Path(sys.argv[1], 'main.swift').write_text('import SwiftUI\n' + s)
PY
mkdir -p build
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -O -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$B/MacOS/deskpet"
mkdir -p "$T/support" "$T/cache"
export DESKPET_SUPPORT_DIR="$T/support" DESKPET_CACHE_DIR="$T/cache" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
codesign --force --sign - "$T/Probe.app"
"$B/MacOS/deskpet"
