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
live_count = os.environ.get('PERF_LIVE_COUNT') == '1'
start = s.index('        signals.start();'); end = s.index('\n    }', start)
common = r'''
        defaults.set(true, forKey:"deskpetWelcomed")
        startDesktop(); refreshAppearance()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
            let appStart = ProcessInfo.processInfo.systemUptime
            idleTimer?.invalidate(); chatTimer?.invalidate()          // ひとりでに歩き出したり話したりして、数が変わらないように
            _ = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "deskpet perf probe")   // タイマーが粗くならないように（画面は眠ったまま）
            let model = studio.model
'''
# 止まったまま（idle.paused == true）の判定を確かめる共通の部品。画面がスリープのとき（checks）も点いているとき（livecount）も使う。
# 呼ぶ側が先に「止まっている」状態にしておく。古い版（idle が無い）では要らないので入れない
helpers = r'''
            func samplePoints() -> (body: CGPoint, clear: CGPoint)? {          // いまの絵で、体の上の点と、枠の中の透明な点（画面座標）
                let kk = petSize.height / petHeight, pf = petFrame
                var b: CGPoint?, c: CGPoint?
                for iy in stride(from: 4, to: Int(petHeight), by: 6) { for ix in stride(from: 4, to: Int(petHeight * 192 / 208), by: 6) {
                    let lp = CGPoint(x: CGFloat(ix), y: CGFloat(iy)), sp = CGPoint(x: pf.minX + lp.x * kk, y: pf.minY + lp.y * kk)
                    if scene.hits(lp) { if b == nil { b = sp } } else if c == nil { c = sp }
                } }
                if let b, let c { return (b, c) }
                return nil
            }
            /// 描画が止まったまま、マウス位置を与えて（pointerStep(at:)）クリック透過・近くのタイマーが働くこと
            func pointerChecks() {
                guard let p = samplePoints() else { require(false, "体の点と透明な点が見つかった"); return }
                let pf = petFrame, far = CGPoint(x: pf.maxX + 600, y: pf.maxY + 600)
                let gazeWas = gazeOn; gazeOn = false; require(!mo.pass, "クリック透過の設定（petPass）はオフ")       // 利用者と同じ視線オフ（オンだと近づいただけで起きる）。設定画面を通すと refresh で起きてしまうので、直接は触らない
                require(idle.enabled && idle.monitorCount == 2, "オンのとき、マウスの監視は 2 つ（global と local）")
                require(idle.paused && view.isPaused, "マウスの判定を確かめる前に、描画が止まっている")
                // 利用者の本物のマウスが近くにあると、目で追う傾きが残っていて、視線オフにした瞬間に戻り始めて起きてしまう。傾きは起こさずに 0 にしておく
                scene.body.zRotation = 0; scene.gazeEasing = false; scene.gaze = nil
                panel.ignoresMouseEvents = true
                idle.pointerStep(at: p.body)
                require(idle.paused && view.isPaused && !panel.ignoresMouseEvents, "止まったまま：体の点 → ignoresMouseEvents が false")
                require(idle.nearTimerActive, "キャラの近くに来ると、近くのタイマーが起きる")
                idle.pointerStep(at: p.clear)
                require(idle.paused && panel.ignoresMouseEvents, "止まったまま：枠の中の透明な点 → true")
                idle.pointerStep(at: p.body)
                require(idle.paused && !panel.ignoresMouseEvents, "止まったまま：体に戻ると false")
                idle.pointerStep(at: far)
                require(idle.paused && panel.ignoresMouseEvents, "止まったまま：遠い点 → true")
                require(!idle.nearTimerActive, "離れると、近くのタイマーが止まる")
                gazeOn = gazeWas
            }
            /// 設定のオン・オフで、マウスの監視が 2 つ ⇔ 0 になり、二重に増えない
            func monitorChecks() {
                model.set("petIdlePause", false)
                require(!idle.enabled && idle.monitorCount == 0 && !idle.nearTimerActive, "オフにすると、マウスの監視は 0・近くのタイマーも無い")
                model.set("petIdlePause", true)
                require(idle.enabled && idle.monitorCount == 2, "オンに戻すと、監視は 2 つ")
                model.set("petIdlePause", true); refreshAppearance()
                require(idle.monitorCount == 2, "オンのまま設定を反映し直しても 2 つのまま（二重に増えない）")
//HANDLER_CHECKS
            }
            /// 止まっているとき、起こさずに見た目を変えていた 2 か所（メニューの「目で追う」オフ・視差効果の切り替え）が起こす
            func wakeGazeCheck() {                           // 呼ぶ側が先に止めておく
                gazeOn = true; scene.body.zRotation = 0.05
                require(idle.paused && view.isPaused, "起こす確認の前に、止まっている（目で追う）")
                toggleGaze()
                require(!idle.paused && !view.isPaused && scene.body.zRotation == 0, "止まっていても、メニューの「目で追う」をオフにすると起きる")
                gazeOn = true
            }
            func wakeReduceCheck() {                         // 呼ぶ側が先に止めておく
                require(idle.paused && view.isPaused, "起こす確認の前に、止まっている（視差効果）")
                mo.systemReduceChanged()
                require(!idle.paused && !view.isPaused, "止まっていても、視差効果の切り替えで起きる")
            }
'''
# 監視のハンドラ（startMonitors が登録しているのと同じ名前つきの関数）が、判定（pointerStep）へ届くこと。何もしないハンドラに壊すと落ちる（touch-3）。
# 画面の描画に頼らない：global は他アプリ宛てで合成できないのでハンドラを直接呼び、local も同じハンドラを呼ぶ。pointerEvent は 0.016 秒より近いと間引くので、呼ぶ前に 0.03 秒あける
# （待つのは Thread.sleep。入れ子の RunLoop は SpriteKit の描画を止めるので使わない）。ハンドラを名前で持たない古い版では入れない
handler_checks = r'''
                let hev = NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
                Thread.sleep(forTimeInterval: 0.03); let hs0 = idle.pointerSteps
                idle.globalHandler(hev)
                require(idle.pointerSteps == hs0 + 1, "global 監視のハンドラ → pointerStep（判定が進む）")
                Thread.sleep(forTimeInterval: 0.03); let hs1 = idle.pointerSteps
                let hback = idle.localHandler(hev)
                require(hback != nil && idle.pointerSteps == hs1 + 1, "local 監視のハンドラ → pointerStep（判定が進み、イベントはそのまま返す）")
'''
idle_src = Path('Sources/IdlePause.swift').read_text() if Path('Sources/IdlePause.swift').exists() else ''
helpers = helpers.replace('//HANDLER_CHECKS\n', handler_checks if 'var globalHandler' in idle_src else '')
if 'lazy var idle' not in s: helpers = ''
common = common + helpers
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
            while Date().timeIntervalSince(t0) < 1.2 {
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
            let nPts = 50_000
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
                let d0 = SheetCache.decodeCount
                let (s, _) = timed(sheetURL)
                require(!s.fromCache && s.cols == cold.cols && s.footGap == cold.footGap, "\(what)：捨てて元の絵から作り直した")
                require(SheetCache.decodeCount == d0, "\(what)：検算に落ちたものは、PNG を復号する前に捨てた（復号 0 回）")
                SheetCache.drain()
                let (s2, _) = timed(sheetURL)
                require(s2.fromCache && SheetCache.decodeCount == d0 + 1, "\(what)：作り直したあとはまた保存から読める（復号 1 回）")
            }
            func writeSmallPNG(to url: URL) {
                let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); _ = CGImageDestinationFinalize(dest)
            }
            let jsonURL = SheetCache.dir.appendingPathComponent(saved.first { $0.hasSuffix(".json") }!), pngURL = SheetCache.dir.appendingPathComponent(saved.first { $0.hasSuffix(".png") }!)
            rebuilds("情報の列の数が違う") { var m = try! JSONDecoder().decode(SheetRecord.self, from: Data(contentsOf: jsonURL)); m.meta.cols = (m.meta.cols == 8 ? 16 : 8); try! JSONEncoder().encode(m).write(to: jsonURL) }
            rebuilds("情報の幅が 1 違う") { var m = try! JSONDecoder().decode(SheetRecord.self, from: Data(contentsOf: jsonURL)); m.meta.width += 1; try! JSONEncoder().encode(m).write(to: jsonURL) }
            rebuilds("PNG が途中で切れている") { let d = try! Data(contentsOf: pngURL); try! d.prefix(d.count / 3).write(to: pngURL) }
            rebuilds("PNG の真ん中の 1 バイトだけ違う（大きさは同じ）") { var d = try! Data(contentsOf: pngURL); d[d.count / 2] ^= 0x55; try! d.write(to: pngURL) }
            rebuilds("PNG が別の大きさ") { writeSmallPNG(to: pngURL) }
            rebuilds("PNG の絵の大きさだけ違う（ファイルの大きさ・チェックサムは情報を合わせてある）") {
                writeSmallPNG(to: pngURL)
                var m = try! JSONDecoder().decode(SheetRecord.self, from: Data(contentsOf: jsonURL)); let b = try! Data(contentsOf: pngURL)
                m.pngBytes = b.count; m.pngSum = SheetCachePure.checksum(b); try! JSONEncoder().encode(m).write(to: jsonURL)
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
            require(SheetCache.limit == 8 && SheetCachePure.maxFiles == 8, "残す組の数の既定は 8")
            SheetCache.limit = 3                                  // 試験の時間を縮めるため、小さくして削り方だけ確かめる（本番は 8）
            for i in 0..<5 {
                try! fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000 + Double(i) * 100)], ofItemAtPath: copy.path)
                _ = timed(copy, scale: 1); SheetCache.drain()
            }
            let after = files(), mine = after.filter(SheetCachePure.isCacheName), jsonCount = mine.filter { $0.hasSuffix(".json") }.count
            print("CACHE 5 回作ったあとのファイル数（残す組 3）", after.count, "（情報", jsonCount, "個）")
            SheetCache.limit = SheetCachePure.maxFiles
            require(jsonCount <= 3 && jsonCount >= 1 && mine.filter { $0.hasSuffix(".png") }.count == jsonCount && mine.count == jsonCount * 2, "保存は最大 8 組（PNG と情報が対で、余りが無い）")
            require(after.contains("notes.txt") && after.contains("0123456789ABCDEF.png"), "決まった名前でないファイルは消さない")
            try? fm.removeItem(at: copy)
            // 書き込めない保存先でも黙って元の方法で続く
            setenv("DESKPET_CACHE_DIR", "/dev/null/deskpet-cache", 1)
            if SheetCache.dir.path.hasPrefix("/dev/null") {
                let (s, _) = timed(sheetURL, scale: 1.25); SheetCache.drain()
                require(!s.fromCache && s.cols == cold.cols, "書き込めない保存先でも Sheet は作れる")
            } else { print("SKIP 環境変数を途中で変えても反映されないので、書き込めない保存先の確認は飛ばした") }
            setenv("DESKPET_CACHE_DIR", cacheRoot, 1)


            // ---- 案 5 クリック判定を小さく／省エネ中は偶数列だけ ----
            let sh = scene.sheet
            let fullBytes = sh.width * sh.height
            print("MASK クリック判定用 \(fullBytes / 1024) KB → \(sh.mask.byteCount / 1024) KB（\(sh.width)×\(sh.height)・\(sh.cols)×\(sh.rows) コマ）")
            require(sh.mask.byteCount * 30 < fullBytes, "判定用が 1/30 未満")
            // 古い方法（縮める前の alpha を 1 画素 1 バイトで持つ）を作り直して、同じ点で比べる
            guard let osrc = CGImageSourceCreateWithURL(sheetURL as CFURL, nil), let oimg = CGImageSourceCreateImageAtIndex(osrc, 0, nil),
                  let octx = CGContext(data: nil, width: sh.width, height: sh.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { print("FAIL 古い判定を作れない"); exit(1) }
            octx.interpolationQuality = .high
            octx.draw(oimg, in: CGRect(x: 0, y: 0, width: sh.width, height: sh.height))
            let old = alphaMap(octx.makeImage()!)
            let W = sh.width, H = sh.height
            func edge(_ x: Int, _ y: Int, _ o: Bool) -> Bool {          // 3×3 の中に反対の判定の画素がある（輪郭の 1 画素以内）
                for dy in -1...1 { for dx in -1...1 { let xx = x + dx, yy = y + dy
                    if xx >= 0, yy >= 0, xx < W, yy < H, (old[yy * W + xx] > 40) != o { return true } } }
                return false
            }
            var gen = SystemRandomNumberGenerator()
            let N = 300_000
            var used = 0, opaquePts = 0, mism = 0, lost = 0, far = 0, edgePts = 0
            for _ in 0..<N {
                let r = Int.random(in: 0..<sh.rows, using: &gen), c = Int.random(in: 0..<sh.cols, using: &gen)
                let u = Double.random(in: 0..<1, using: &gen), v = Double.random(in: 0..<1, using: &gen)
                let x = Int((Double(c) + u) * Double(W) / Double(sh.cols)), y = Int((Double(r) + v) * Double(H) / Double(sh.rows))
                guard x < W, y < H else { continue }
                used += 1
                let o = old[y * W + x] > 40, n = sh.opaque(row: r, col: c, u: u, v: v)
                if o { opaquePts += 1 }
                let e = edge(x, y, o)
                if e { edgePts += 1 }
                if o != n { mism += 1; if o && !n { lost += 1 }; if !e { far += 1 } }
            }
            print(String(format: "HIT 同じ点 %d 個で比べた：不透明 %d 点・輪郭の 1 画素以内 %d 点。不一致 %d 点（全体の %.4f%%・輪郭付近の点の %.2f%%）。うち古い判定で当たりなのに新しいは外れ %d 点、輪郭から離れた不一致 %d 点",
                         used, opaquePts, edgePts, mism, Double(mism) / Double(used) * 100, Double(mism) / Double(max(edgePts, 1)) * 100, lost, far))
            require(lost == 0 && far == 0, "輪郭付近以外では全部一致（取りこぼしなし）")
            // 足もとの高さは縮める前の値で計算している：古い alpha から同じ式で求めた値と同じ
            let cH = H / sh.rows, cW = W / sh.cols
            let oldFoot: [[CGFloat]] = (0..<sh.rows).map { r in (0..<sh.cols).map { c in
                for k in 0..<cH { let y = (r + 1) * cH - 1 - k; let row = y * W + c * cW
                    if (0..<cW).contains(where: { old[row + $0] > 40 }) { return CGFloat(k) / CGFloat(cH) } }
                return 0 } }
            require(oldFoot == sh.footGap, "足もとの高さ（footGap）は縮める前の値と同じ")
            // 省エネ中は 16 コマの絵でも偶数列だけ（元のコマ・元の長さ）
            model.set("petEco", true); model.set("petEcoBattery", true)
            mo.onBattery = false
            require(!scene.thin, "電源につながっていれば thin ではない")
            let total = Motion.idle.frames.reduce(0, +)
            let full = scene.steps(.idle)
            mo.onBattery = true
            require(scene.thin, "省エネになると thin")
            let thin = scene.steps(.idle)
            print("STEPS idle 通常 \(full.count) コマ（最短 \(full.map { $0.dur }.min()!) 秒）→ 省エネ \(thin.count) コマ \(thin.map { $0.col })")
            require(abs(full.reduce(0) { $0 + $1.dur } - total) < 1e-9 && abs(thin.reduce(0) { $0 + $1.dur } - total) < 1e-9, "1 周の長さは変わらない")
            if sh.cols == 16 {
                require(full.count == 12 && thin.count == 6, "16 コマ：通常 12 ステップ → 省エネ 6 ステップ")
                require(thin.map { $0.col } == [0, 2, 4, 6, 8, 10] && thin.map { $0.dur } == Motion.idle.frames, "偶数列だけ・元の長さ")
                require(scene.steps(.right).map { $0.col } == [0, 2, 4, 6, 8, 10, 12, 14] && scene.steps(.right).count == Motion.right.frames.count, "歩きも偶数列だけ")
            } else {
                require(full.count == 6 && thin.count == 6 && thin.map { $0.col } == [0, 1, 2, 3, 4, 5], "8 コマの絵は省エネでも今まで通り")
            }
            mo.onBattery = false
            require(!scene.thin && scene.steps(.idle).count == full.count, "電源に戻すと元のコマ数に戻る")
            model.set("petEco", false); mo.onBattery = true
            require(!scene.thin, "省エネ（自動）がオフなら thin にならない")
            model.set("petEco", true); mo.onBattery = false


            // ---- 案 2 止まっている間は描かない（設定 petIdlePause。既定オン） ----
            // 既定はオン。起動してすぐ（設定を何も触らないまま）止める仕組みが動いている
            require(StudioPrefs.defaultValues["petIdlePause"] as? Bool == true && model.bool("petIdlePause") && idle.enabled && scene.timeDriven && scene.quantizeBreath, "既定はオン（止まっている間は描かない）")
            // 画面が点いていれば本物の描画（SpriteKit）が動くので、擬似ループは使わない。スリープなら擬似ループで数える
            let live = CGDisplayIsAsleep(CGMainDisplayID()) == 0 && ProcessInfo.processInfo.environment["PERF_FORCE_SIM"] != "1"    // PERF_FORCE_SIM=1：画面が点いていても擬似ループで確かめる
            print(live ? "DISPLAY 画面は点いている：実際の描画で数える（擬似ループは使わない）" : "DISPLAY 画面はスリープ中：擬似ループで数える（実描画ではない）")
            func quiet() {                                         // 擬似の描画ループを始める前に、動いているものを片づける
                bubble.hide(); bubble.orderOut(nil)                   // 吹き出しは消える動き（0.25 秒）を待たずに消す
                scene.play(.idle)                                     // 画面がスリープだと SKAction は終わらないので、始めた演出も消す
                scene.pet.enumerateChildNodes(withName: "*") { n, _ in n.removeAllActions() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            // 画面がスリープしていると SpriteKit の描画は来ないので、表示の更新（20 回/秒）の代わりに scene.update を 0.05 秒おきに呼ぶ。
            // view.isPaused が true の間は呼ばない（止まった描画は呼ばれない）。数えるのは frameCount（描いた回数）
            // manual: true なら、画面が点いていても scene.update を自分で呼んで進める（止まったままの確認で「止まった状態」を作るため）
            func pump(_ seconds: Double, manual: Bool = false, until stop: () -> Bool = { false }, _ each: () -> Void = {}) {
                let start = ProcessInfo.processInfo.systemUptime, end = start + seconds
                var nextTick = start
                while ProcessInfo.processInfo.systemUptime < end, !stop() {
                    let now = ProcessInfo.processInfo.systemUptime
                    if now >= nextTick {
                        nextTick += 0.05; if nextTick < now { nextTick = now + 0.05 }
                        if (!live || manual) && !view.isPaused { scene.update(CACurrentMediaTime()) }
                        each()
                    }
                    RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.003))
                }
            }
            func sim(_ seconds: Double) -> (draws: Int, wakes: Int, pauses: Int) {
                let f0 = frameCount, w0 = idle.wakeCount, p0 = idle.pauseCount
                pump(seconds)
                return (frameCount - f0, idle.wakeCount - w0, idle.pauseCount - p0)
            }
            if live { print("SKIP 画面が点いているときの実描画の数え方は PERF_LIVE_COUNT=1（入れ子のループが SpriteKit の描画を止めてしまうため、ここの擬似ループは使わない）") }
            if !live {
            model.set("petIdlePause", false)                      // 比べるために、いったんオフにして「今まで」を数える
            quiet()
            let base = sim(1.0)
            print("IDLE 設定オフ（今まで）1 秒で描いた回数", base.draws, "→ 1 秒あたり", String(format: "%.1f", Double(base.draws) / 1.0))
            require(base.draws >= 16 && base.pauses == 0 && !view.isPaused, "オフのあいだは止めない")
            model.set("petIdlePause", true)
            print("DEBUG-state enabled=\(idle.enabled) timeDriven=\(scene.timeDriven) q=\(scene.quantizeBreath) manual=\(scene.manualCalm) motion=\(scene.motion) rest=\(scene.rest) sleeping=\(scene.sleeping) paused=\(idle.paused)")
            require(idle.enabled && scene.timeDriven && scene.quantizeBreath && scene.manualCalm, "オンにすると反映（待機ループを時刻で進める）")
            quiet()
            let on = sim(1.6)
            let perSec = Double(on.draws) / 1.6
            print("IDLE オン 1.6 秒で描いた回数", on.draws, "→ 1 秒あたり", String(format: "%.1f", perSec), "（止めた", on.pauses, "回・起こした", on.wakes, "回。", live ? "実際の描画" : "擬似ループ＝実描画ではない", "）")
            print("IDLE 描き続ける理由", idle.busyNow())
            require(on.draws > 0, "待機中も 0 回ではない（コマと呼吸が替わるときは描く）")
            require(on.draws <= (sh.cols == 16 ? 28 : 20), "待機 1.6 秒の描画回数が目安以下（\(sh.cols) コマ・擬似ループ）")
            require(on.pauses > 3 && on.wakes > 3, "止めたり起こしたりしている")
            // 止めない理由があるあいだは止めない／起こす出来事で起きる
            func stays(_ name: String, _ f: () -> Void, _ undo: () -> Void = {}) {
                quiet(); pump(0.15); f(); idle.wake()      // 吹き出しのように、出ても起こさないものがあるので、ここで 1 回起こす
                var everPaused = false
                pump(0.3) { if idle.paused { everPaused = true } }
                require(!everPaused, "止めない：\(name)")
                undo()
            }
            stays("歩いている（tween）", { animate("probe", duration: 5) { _ in } }, { cancelAnimation("probe") })
            stays("吹き出しが出ている", { bubble.say("確認です。", near: petFrame, hold: 10) }, { bubble.hide() })
            stays("眠っている", { scene.setSleeping(true) }, { scene.setSleeping(false) })
            stays("体をつぶす演出の最中", { scene.squash(0.07) }, {})
            stays("窓に乗っている間の追従（毎フレームの登録）", { onEachFrame("probe") { _ in } }, { onEachFrame("probe", nil) })
            stays("回数つきの動き", { scene.play(.waving, loops: 3) }, {})
            for (name, f) in [("動きの再生", { self.scene.play(.waving, loops: 1) }), ("窓の移動", { self.movePet(to: CGPoint(x: self.petOrigin.x + 3, y: self.petOrigin.y)) }),
                              ("歩きの開始", { self.animate("probe2", duration: 1) { _ in } }), ("設定の反映", { self.refreshAppearance() })] as [(String, () -> Void)] {
                quiet(); pump(1.2, until: { idle.paused })
                require(idle.paused && view.isPaused, "いったん止まった：\(name)")
                f()
                require(!view.isPaused && !idle.paused, "止まっていても起きる：\(name)")
                cancelAnimation("probe2")
            }
            }
            // クリック透過：透明な所では ignoresMouseEvents が true、体の上では false（マウス位置を与えて直接呼ぶ）
            quiet(); let kk = petSize.height / petHeight, pf = petFrame
            var bodyPt: CGPoint?, clearPt: CGPoint?
            for iy in stride(from: 4, to: Int(petHeight), by: 6) { for ix in stride(from: 4, to: Int(petHeight * 192 / 208), by: 6) {
                let lp = CGPoint(x: CGFloat(ix), y: CGFloat(iy))
                if scene.hits(lp) { if bodyPt == nil { bodyPt = CGPoint(x: pf.minX + lp.x * kk, y: pf.minY + lp.y * kk) } }
                else if clearPt == nil { clearPt = CGPoint(x: pf.minX + lp.x * kk, y: pf.minY + lp.y * kk) }
            } }
            model.set("petPass", false)
            if let b = bodyPt, let c = clearPt {
                panel.ignoresMouseEvents = true;  hitTest(at: b); require(!panel.ignoresMouseEvents, "体の上では ignoresMouseEvents が false")
                hitTest(at: c); require(panel.ignoresMouseEvents, "キャラの枠の中の透明な所では true")
                hitTest(at: CGPoint(x: pf.maxX + 400, y: pf.maxY + 400)); require(panel.ignoresMouseEvents, "遠くでは true")
                hitTest(at: b); require(!panel.ignoresMouseEvents, "体に戻ると false")
            } else { require(false, "体の点と透明な点が見つかった") }
            // 描画が止まったまま（idle.paused == true）の判定：マウス位置を与えて pointerStep(at:) を通す（監視→pointerStep→pointerTick→hitTest の道）
            // 画面が点いている既定の実行でも必ず走らせる（touch-4）。止まった状態は擬似ループ（manual）で作る。判定は位置を与えて直接呼ぶので、実描画の数え方（live）とは関係ない
            do {
                var stoppedRan = 0
                func stopped() { quiet(); pump(1.2, manual: true, until: { idle.paused }) }
                stopped()
                pointerChecks(); stoppedRan += 1
                stopped()
                wakeGazeCheck(); stoppedRan += 1
                stopped()
                wakeReduceCheck(); stoppedRan += 1
                monitorChecks(); stoppedRan += 1
                let kind = live ? "実描画の画面" : "擬似ループの画面"
                require(stoppedRan == 4, "止まったままの確認（pointerChecks・wakeGazeCheck・wakeReduceCheck・monitorChecks）が、画面の点灯に関係なく全部走った（\(kind)）")
            }
            // オフに戻す：すぐ今まで通りに戻る
            model.set("petIdlePause", false)
            require(!idle.enabled && !scene.timeDriven && !scene.quantizeBreath && !view.isPaused && !scene.manualCalm, "オフに戻すと今まで通り（SKAction・連続の呼吸・止めない）")
            if !live {
                quiet()
                let off = sim(1.0)
                require(off.draws >= 15 && off.pauses == 0, "オフに戻したあと止めない（\(off.draws) 回/秒）")
            }
            animate("probe3", duration: 0.2) { _ in }; cancelAnimation("probe3")
            model.set("petIdlePause", true)                       // 既定（オン）に戻してから、設定画面の画像を撮る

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
            print("TIME-APP 確認用アプリの動いた時間", String(format: "%.1f", ProcessInfo.processInfo.systemUptime - appStart), "秒")
            print("OK live-perf", frameCount); exit(0)
        }'''
livecount = r'''
            // 画面が点いているときの、実際の描画での確認（SpriteKit の描画は main キューで来るので、入れ子のループは使わず asyncAfter でつなぐ）
            guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { print("SKIP 画面がスリープ中：実描画は数えられない"); exit(4) }
            let sh = scene.sheet, dur = 5.0                           // appStart・model・歩きや話しかけのタイマー停止・App Nap 対策は共通部分（common）にある
            func quiet() {
                bubble.hide(); bubble.orderOut(nil); scene.play(.idle)
            }
            let sess = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
            print("LIVE-STATE occlusion=\(panel.occlusionState.contains(.visible)) visible=\(panel.isVisible) screen=\(String(describing: panel.screen?.localizedName)) frame=\(panel.frame) locked=\(String(describing: sess["CGSSessionScreenIsLocked"])) onConsole=\(String(describing: sess["kCGSSessionOnConsoleKey"])) fps=\(view.preferredFramesPerSecond) viewPaused=\(view.isPaused) scenePaused=\(scene.isPaused) active=\(NSApp.isActive)")
            func cpuNow() -> (Double, Double) { (Double(clock()) / Double(CLOCKS_PER_SEC), ProcessInfo.processInfo.systemUptime) }
            print("LIVE 画面は点いている。\(sh.cols)×\(sh.rows) コマ・各 \(Int(dur)) 秒・既定の petIdlePause=\(model.bool("petIdlePause"))（起動直後の状態）")
            require(model.bool("petIdlePause") && idle.enabled && scene.timeDriven, "既定でオン（設定に触らずに動いている）")
            model.set("petIdlePause", false); quiet()
            let f0 = frameCount, c0 = cpuNow(), pOff0 = idle.pauseCount
            DispatchQueue.main.asyncAfter(deadline: .now() + dur) { [self] in
                let off = frameCount - f0, c1 = cpuNow()
                let offCPU = (c1.0 - c0.0) / (c1.1 - c0.1) * 100
                require(!idle.enabled && !view.isPaused && idle.pauseCount == pOff0, "オフのあいだは止めない")
                model.set("petIdlePause", true); quiet()
                let f1 = frameCount, w1 = idle.wakeCount, p1 = idle.pauseCount, d0 = cpuNow()
                DispatchQueue.main.asyncAfter(deadline: .now() + dur) { [self] in
                    let on = frameCount - f1, d1 = cpuNow()
                    let onCPU = (d1.0 - d0.0) / (d1.1 - d0.1) * 100
                    print(String(format: "LIVE 実描画 %d 秒：設定オフ %d 回（%.1f/秒・CPU %.2f%%）→ オン %d 回（%.1f/秒・CPU %.2f%%）。止めた %d 回・起こした %d 回", Int(dur), off, Double(off) / dur, offCPU, on, Double(on) / dur, onCPU, idle.pauseCount - p1, idle.wakeCount - w1))
                    print("LIVE 描き続ける理由", idle.busyNow())
                    require(off >= Int(dur * 14), "オフは今まで通り 1 秒 14 回以上描く（\(off)）")
                    require(on > 0 && Double(on) < Double(off) * 0.8, "オンは 0 回ではなく、オフの 8 割未満（\(on) / \(off)）")
                    require(idle.pauseCount - p1 > 3 && idle.wakeCount - w1 > 3, "実際に止めたり起こしたりしている")
                    // クリック透過（マウス位置を与えて直接呼ぶ）。止まっていても正しく切り替わる
                    let kk = petSize.height / petHeight, pf = petFrame
                    var bodyPt: CGPoint?, clearPt: CGPoint?
                    for iy in stride(from: 4, to: Int(petHeight), by: 6) { for ix in stride(from: 4, to: Int(petHeight * 192 / 208), by: 6) {
                        let lp = CGPoint(x: CGFloat(ix), y: CGFloat(iy))
                        if scene.hits(lp) { if bodyPt == nil { bodyPt = CGPoint(x: pf.minX + lp.x * kk, y: pf.minY + lp.y * kk) } }
                        else if clearPt == nil { clearPt = CGPoint(x: pf.minX + lp.x * kk, y: pf.minY + lp.y * kk) }
                    } }
                    model.set("petPass", false)
                    guard let b = bodyPt, let c = clearPt else { require(false, "体の点と透明な点が見つかった"); return }
                    print("LIVE クリック透過を確かめるときの状態 paused=\(idle.paused)")
                    panel.ignoresMouseEvents = true; hitTest(at: b); require(!panel.ignoresMouseEvents, "体の上では ignoresMouseEvents が false")
                    hitTest(at: c); require(panel.ignoresMouseEvents, "キャラの枠の中の透明な所では true")
                    hitTest(at: CGPoint(x: pf.maxX + 400, y: pf.maxY + 400)); require(panel.ignoresMouseEvents, "遠くでは true")
                    hitTest(at: b); require(!panel.ignoresMouseEvents, "体に戻ると false")
                    // 目で追う：止まっているときにマウスが近くで動いたら、起きて追う（マウス位置を与えて直接呼ぶ）
                    gazeOn = true
                    func waitPaused(_ left: Int, _ then: @escaping () -> Void) {
                        if idle.paused || left == 0 { then() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { waitPaused(left - 1, then) } }
                    }
                    waitPaused(40) { [self] in
                        pointerChecks()                         // 止まったまま、マウス位置を与えた判定（クリック透過・近くのタイマー）
                        require(idle.paused && view.isPaused, "目で追う確認の前に、止まっている")
                        let head = CGPoint(x: petFrame.midX, y: petFrame.minY + petFrame.height * 0.72)
                        gazeTick(0.05, mouse: CGPoint(x: head.x - 200, y: head.y))
                        let moved = scene.body.zRotation != 0 || scene.gaze != nil
                        print("LIVE 目で追う：マウスが近くで動いた直後 zRotation=\(scene.body.zRotation) gaze=\(String(describing: scene.gaze)) paused=\(idle.paused)")
                        require(moved && !view.isPaused && !idle.paused, "止まっていても、目で追う動きで起きる")
                        // 追い終わるまで描き続け（easing）、離れたら元へ戻る
                        for _ in 0..<400 { gazeTick(0.05, mouse: CGPoint(x: head.x - 200, y: head.y)) }
                        require(scene.gazeEasing == false, "追い終わると easing が終わる")
                        gazeTick(0.05, mouse: CGPoint(x: head.x + 5000, y: head.y))
                        // 起こさずに見た目を変えていた 2 か所と、監視のオン・オフ（止まるのを待つたびに asyncAfter でつなぐ）
                        waitPaused(40) { [self] in
                            wakeGazeCheck()
                            waitPaused(40) { [self] in
                                wakeReduceCheck()
                                monitorChecks()
                                print("TIME-APP 確認用アプリの動いた時間", String(format: "%.1f", ProcessInfo.processInfo.systemUptime - appStart), "秒")
                                print("OK live-count"); exit(0)
                            }
                        }
                    }
                }
            }
'''
if live_count:
    body = common + livecount + '\n        }'
elif peak_only:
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
