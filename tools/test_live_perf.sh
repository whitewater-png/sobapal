#!/bin/bash
# perf レーン（案 1〜6）の画面側の確認。毎回別のアプリ ID の確認用アプリで、アプリの関数を直接動かして require で確かめる。
# 本物の deskpet.app は起動しない。データの置き場は一時フォルダ。20 秒以内に終わる。
# 環境変数 PERF_BENCH_ONLY=1: 設定の読み直しの確認は飛ばし、1 フレームあたりの時間だけ測る（古い版との比較用）
#         PERF_PEAK_ONLY=1: 起動 2 秒後の最大メモリ（ru_maxrss）だけ表示して終わる。PERF_RUNS=回数、PERF_CACHE_DIR=縮めた絵の保存先（同じ所を使い回すと 2 回目からキャッシュから読む）
#         PERF_SHEET=絵のファイル（既定 work/sheet.webp。16 コマは work/sheet16.webp）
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
peak_only = os.environ.get('PERF_PEAK_ONLY') == '1'
start = s.index('        signals.start();'); end = s.index('\n    }', start)
common = r'''
        defaults.set(true, forKey:"deskpetWelcomed")
        startDesktop(); refreshAppearance()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
            let model = studio.model
'''
peak = r'''
            var ru = rusage(); getrusage(RUSAGE_SELF, &ru)
            print(String(format: "PEAK 起動 2 秒後の最大メモリ %.1f MB（%d×%d コマ%@）", Double(ru.ru_maxrss) / 1048576, scene.sheet.cols, scene.sheet.rows, FROMCACHE))
'''
peak = peak.replace('FROMCACHE', '"・保存から読んだ=\\(scene.sheet.fromCache)"' if 'let fromCache' in s else '""')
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


            // ---- 案 4 縮めた絵の保存 ----
            let cacheRoot = ProcessInfo.processInfo.environment["DESKPET_CACHE_DIR"] ?? ""
            require(!cacheRoot.isEmpty && SheetCache.dir.path.hasPrefix(cacheRoot), "保存先は確認用の一時フォルダ（\(SheetCache.dir.path)）")
            let fm = FileManager.default
            SheetCache.drain()
            try? fm.removeItem(at: SheetCache.dir)
            let sheetURL = Bundle.main.url(forResource: "sheet", withExtension: "webp")!
            func timed(_ url: URL, scale: CGFloat = 2) -> (Sheet, Double) {
                let t = ProcessInfo.processInfo.systemUptime
                let r = Sheet(url: url, pointHeight: petHeight, backingScale: scale)!
                return (r, (ProcessInfo.processInfo.systemUptime - t) * 1000)
            }
            func files() -> [String] { ((try? fm.contentsOfDirectory(atPath: SheetCache.dir.path)) ?? []).sorted() }
            let (cold, coldMs) = timed(sheetURL)
            require(!cold.fromCache, "1 回目は元の絵から作る")
            SheetCache.drain()
            let saved = files()
            let savedBytes = saved.reduce(0) { $0 + ((try? fm.attributesOfItem(atPath: SheetCache.dir.appendingPathComponent($1).path))?[.size] as? Int ?? 0) }
            print("CACHE 保存したファイル", saved, "合計", savedBytes / 1024, "KB")
            require(saved.count == 2 && saved.allSatisfy(SheetCachePure.isCacheName), "PNG と情報の 2 ファイルが保存された")
            var warm = timed(sheetURL)
            for _ in 0..<2 { let w = timed(sheetURL); if w.1 < warm.1 { warm = w } }
            require(warm.0.fromCache, "2 回目は保存から読む")
            print(String(format: "TIME Sheet を作る時間 元の絵から %.0f ms → 保存から %.0f ms（%d×%d コマ）", coldMs, warm.1, cold.cols, cold.rows))
            require(warm.0.cols == cold.cols && warm.0.rows == cold.rows && warm.0.width == cold.width && warm.0.height == cold.height, "表示用の絵の大きさ・列・行が同じ")
            require(warm.0.footGap == cold.footGap, "足もとの高さが同じ")
            var rng = SystemRandomNumberGenerator(), diffPts = 0
            let nPts = 200_000
            for _ in 0..<nPts {
                let r = Int.random(in: 0..<cold.rows, using: &rng), c = Int.random(in: 0..<cold.cols, using: &rng)
                let u = Double.random(in: 0..<1, using: &rng), v = Double.random(in: 0..<1, using: &rng)
                if cold.opaque(row: r, col: c, u: u, v: v) != warm.0.opaque(row: r, col: c, u: u, v: v) { diffPts += 1 }
            }
            print("CACHE クリック判定の不一致", diffPts, "/", nPts)
            require(diffPts == 0, "保存から読んでもクリック判定が同じ")
            // 見た目：同じコマを描いて比べる（PNG を通しても同じ絵か）
            func pixels(_ img: CGImage) -> [UInt8] {
                var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
                buf.withUnsafeMutableBytes { p in
                    let ctx = CGContext(data: p.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
                }
                return buf
            }
            var worstPx = 0, sum = 0.0, cnt = 0
            let pick = [(0, 0), (0, cold.cols / 2), (3, 5), (cold.rows - 1, cold.cols - 1), (cold.rows / 2, cold.cols / 3)]
            for (r, c) in pick {
                guard let a = cold.frames[r][c].cgImage() as CGImage?, let b = warm.0.frames[r][c].cgImage() as CGImage?, a.width == b.width, a.height == b.height else { require(false, "コマの絵が取れた \(r),\(c)"); continue }
                let pa = pixels(a), pb = pixels(b)
                for i in 0..<pa.count { let d = abs(Int(pa[i]) - Int(pb[i])); worstPx = max(worstPx, d); sum += Double(d); cnt += 1 }
            }
            print(String(format: "CACHE 見た目の差（5 コマ・全チャンネル 0〜255）最大 %d 平均 %.4f", worstPx, sum / Double(max(cnt, 1))))
            require(worstPx <= 3 && sum / Double(max(cnt, 1)) < 0.05, "保存から読んだ絵が元と見分けがつかない（最大 3 以下）")

            // 壊れた保存・合わない保存は捨てて作り直す
            func rebuilds(_ what: String, _ damage: () -> Void) {
                SheetCache.drain(); damage()
                let (s, _) = timed(sheetURL)
                require(!s.fromCache && s.cols == cold.cols && s.footGap == cold.footGap, "\(what)：捨てて元の絵から作り直した")
                SheetCache.drain()
                let (s2, _) = timed(sheetURL)
                require(s2.fromCache, "\(what)：作り直したあとはまた保存から読める")
            }
            let jsonURL = SheetCache.dir.appendingPathComponent(saved.first { $0.hasSuffix(".json") }!), pngURL = SheetCache.dir.appendingPathComponent(saved.first { $0.hasSuffix(".png") }!)
            rebuilds("情報の列の数が違う") { var m = try! JSONDecoder().decode(SheetRecord.self, from: Data(contentsOf: jsonURL)); m.meta.cols = (m.meta.cols == 8 ? 16 : 8); try! JSONEncoder().encode(m).write(to: jsonURL) }
            rebuilds("情報の幅が 1 違う") { var m = try! JSONDecoder().decode(SheetRecord.self, from: Data(contentsOf: jsonURL)); m.meta.width += 1; try! JSONEncoder().encode(m).write(to: jsonURL) }
            rebuilds("PNG が途中で切れている") { let d = try! Data(contentsOf: pngURL); try! d.prefix(d.count / 3).write(to: pngURL) }
            rebuilds("PNG の真ん中の 1 バイトだけ違う（大きさは同じ）") { var d = try! Data(contentsOf: pngURL); d[d.count / 2] ^= 0x55; try! d.write(to: pngURL) }
            rebuilds("PNG が別の大きさ") {
                let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                let dest = CGImageDestinationCreateWithURL(pngURL as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); _ = CGImageDestinationFinalize(dest)
            }
            rebuilds("情報が壊れた文字") { try! Data("{broken".utf8).write(to: jsonURL) }
            // 元のファイルが変わった（更新日時）・画面の細かさが変わった：別のキーで作り直す
            let copy = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("perf-sheet-\(getpid()).webp")
            try! fm.copyItem(at: sheetURL, to: copy)
            _ = timed(copy); SheetCache.drain()
            require(timed(copy).0.fromCache, "コピーも 2 回目は保存から")
            try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(120)], ofItemAtPath: copy.path)
            require(!timed(copy).0.fromCache, "元のファイルの更新日時が変わったら作り直す")
            SheetCache.drain()
            _ = timed(sheetURL, scale: 1); SheetCache.drain()
            require(!timed(sheetURL, scale: 1.5).0.fromCache, "画面の細かさ（セルの高さ）が変わったら作り直す")
            SheetCache.drain()
            require(timed(sheetURL, scale: 1).0.fromCache && timed(sheetURL, scale: 2).0.fromCache, "細かさごとに別々に保存されている")
            // 最大 8 個。決まった名前でないファイルは消さない
            try! Data("memo".utf8).write(to: SheetCache.dir.appendingPathComponent("notes.txt"))
            try! Data("memo".utf8).write(to: SheetCache.dir.appendingPathComponent("0123456789ABCDEF.png"))
            for i in 0..<10 {
                try! fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000 + Double(i) * 100)], ofItemAtPath: copy.path)
                _ = timed(copy, scale: 1); SheetCache.drain()
            }
            let after = files(), mine = after.filter(SheetCachePure.isCacheName), jsonCount = mine.filter { $0.hasSuffix(".json") }.count
            print("CACHE 10 回作ったあとのファイル数", after.count, "（情報", jsonCount, "個）")
            require(jsonCount <= 8 && mine.filter { $0.hasSuffix(".png") }.count == jsonCount && mine.count == jsonCount * 2, "保存は最大 8 組（PNG と情報が対で、余りが無い）")
            require(after.contains("notes.txt") && after.contains("0123456789ABCDEF.png"), "決まった名前でないファイルは消さない")
            try? fm.removeItem(at: copy)
            // 書き込めない保存先でも黙って元の方法で続く
            setenv("DESKPET_CACHE_DIR", "/dev/null/deskpet-cache", 1)
            if SheetCache.dir.path.hasPrefix("/dev/null") {
                let (s, _) = timed(sheetURL, scale: 1.25); SheetCache.drain()
                require(!s.fromCache && s.cols == cold.cols, "書き込めない保存先でも Sheet は作れる")
            } else { print("SKIP 環境変数を途中で変えても反映されないので、書き込めない保存先の確認は飛ばした") }
            setenv("DESKPET_CACHE_DIR", cacheRoot, 1)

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
if peak_only:
    body = common.replace('DispatchQueue.main.asyncAfter(deadline:.now()+0.4)', 'DispatchQueue.main.asyncAfter(deadline:.now()+2.0)') + peak + tail
else:
    body = common + (bench if bench_only else checks + bench) + tail
s = s[:start] + body + s[end:]
Path(sys.argv[1], 'main.swift').write_text('import SwiftUI\n' + s)
PY
mkdir -p build
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -O -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$B/MacOS/deskpet"
mkdir -p "$T/support" "$T/cache"
export DESKPET_SUPPORT_DIR="$T/support" DESKPET_CACHE_DIR="${PERF_CACHE_DIR:-$T/cache}" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
mkdir -p "$DESKPET_CACHE_DIR"
codesign --force --sign - "$T/Probe.app"
for _ in $(seq "${PERF_RUNS:-1}"); do "$B/MacOS/deskpet"; done
