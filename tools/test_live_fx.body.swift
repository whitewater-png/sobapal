            let started = Date()
            let tag = ProcessInfo.processInfo.environment["FX_TAG"] ?? ""     // 16 コマの絵のときの画像名の後ろ
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded（\(scene.sheet.cols) 列 × \(scene.sheet.rows) 行）")
            idleTimer?.invalidate(); chatTimer?.invalidate(); stopStroll()      // 勝手に歩き出したり話したりしない（確認を乱さない）
            defaults.set(false, forKey: "petStill"); defaults.set(false, forKey: "petEco"); refreshAppearance()
            require(!mo.reduced && !mo.eco && !mo.concealed, "fx: 飾りを出してよい状態（じっとしていない・省エネでない・隠れていない）")

            // ---- 画像と画素の道具 ----
            func snap() -> CGImage? { view.texture(from: scene)?.cgImage() }
            func pixels(_ img: CGImage) -> [UInt8] {
                var a = [UInt8](repeating: 0, count: img.width * img.height * 4)
                a.withUnsafeMutableBytes { b in
                    let c = CGContext(data: b.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    c.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
                }
                return a
            }
            /// 条件に合う画素の数（r g b は 0〜255、不透明なものだけ）
            func count(_ img: CGImage, _ ok: (Int, Int, Int) -> Bool) -> Int {
                let a = pixels(img); var n = 0
                for i in stride(from: 0, to: a.count, by: 4) where a[i + 3] > 200 && ok(Int(a[i]), Int(a[i + 1]), Int(a[i + 2])) { n += 1 }
                return n
            }
            func pink(_ r: Int, _ g: Int, _ b: Int) -> Bool { r > 230 && g > 90 && g < 170 && b > 120 && b < 200 }
            /// 何枚かを横に並べて 1 枚の PNG に（背景は薄い灰色。窓の外は写らないので、窓の中に収まっているかも見える）
            func save(_ imgs: [CGImage], _ name: String, scale: CGFloat = 2) {
                guard let f = imgs.first else { return }
                let gap = 10, w = f.width, h = f.height
                let W = (w + gap) * imgs.count + gap, H = h + 2 * gap
                let ctx = CGContext(data: nil, width: Int(CGFloat(W) * scale / 2), height: Int(CGFloat(H) * scale / 2), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.scaleBy(x: scale / 2, y: scale / 2)
                ctx.setFillColor(CGColor(red: 0.90, green: 0.91, blue: 0.94, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
                ctx.interpolationQuality = .high
                for (i, im) in imgs.enumerated() {
                    let r = CGRect(x: gap + i * (w + gap), y: gap, width: w, height: h)
                    ctx.setFillColor(CGColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1)); ctx.fill(r)
                    ctx.draw(im, in: r)
                }
                guard let out = ctx.makeImage(), let data = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]), data.count > 3000 else { print("FAIL image", name); exit(3) }
                let path = "build/live-fx-" + name + tag + ".png"
                try! data.write(to: URL(fileURLWithPath: path))
                print("OK image", path, data.count, "bytes", out.width, "x", out.height)
            }
            print("LIVE 窓の大きさ", petSize, "頭の位置（idle の先頭コマ）", scene.headPoint(row: 0, col: 0), "idle の頭の枠の上端からの割合", scene.sheet.headGap[0][0])

            // 起動のあいさつの吹き出し（1 秒後に出る）は消しておく（吹き出しが出ている間は「止まっている間は描かない」が止めないため）
            step(1.0) { [self] in bubble.hide() }
            step(0.4) { }

            // ===== 案 21 なでるとハート =====
            var basePink = 0
            step(0) { [self] in
                fx.clear()
                basePink = snap().map { count($0, pink) } ?? 0
                let n = fx.hearts(sparkle: false)
                require((2...4).contains(n) && fx.activeCount == n, "fx21: ハートが 2〜4 個出る（\(n) 個）")
                require(hasFrameHooks, "fx21: 出している間は frame hook がある（止まっている間は描かない、が止めない）")
            }
            var heartShots: [CGImage] = []
            var heartPink = 0
            step(0.42) { [self] in
                if let s = snap() { heartShots.append(s); heartPink = max(heartPink, count(s, pink)) }
                require(heartPink - basePink >= 25, "fx21: 画像にハートが写っている（桃色の画素 \(heartPink)、飾りなしでは \(basePink)）")
            }
            step(0.3) { [self] in if let s = snap() { heartShots.append(s); heartPink = max(heartPink, count(s, pink)) } }
            step(1.4) { [self] in
                require(fx.activeCount == 0 && fx.nodeCount == 0, "fx21: 2 秒後には飾りの節点が消えている")
                require(!hasFrameHooks && !isAnimating("fx.rate"), "fx21: 終わったら frame hook も外れている")
                if let s = snap() { heartShots.append(s); require(count(s, pink) <= basePink + 3, "fx21: 消えたあとの画像に桃色が増えて残らない（\(count(s, pink))、飾りなしでは \(basePink)）") }
                save(heartShots, "hearts")
            }
            step(0.3) { [self] in
                print("LIVE 描き続ける理由", idle.busyNow(), "enabled", idle.enabled, "paused", idle.paused, "view.isPaused", view.isPaused)
                require(idle.paused || !idle.enabled, "fx21: 飾りが消えたあとは、また止まっている間は描かない状態に戻る")
                companion.stroke()
                require(fx.activeCount >= 2, "fx21: なでる関数（Companion.stroke）を呼ぶとハートが出る（\(fx.activeCount) 個）")
                fx.clear()
                require(fx.hearts(sparkle: true) >= 2 && fx.activeCount >= 2, "fx21: 5 回目はキラキラ（hearts(sparkle:)）")
                fx.clear()
                // 出してはいけないとき
                defaults.set(true, forKey: "petStill"); refreshAppearance()
                require(mo.reduced && fx.hearts(sparkle: false) == 0 && fx.activeCount == 0, "fx21: じっとしている設定では出ない")
                defaults.set(false, forKey: "petStill"); refreshAppearance()
                defaults.set(true, forKey: "petEco"); defaults.set(true, forKey: "petEcoBattery"); refreshAppearance()
                // 省エネは低電力モードか高温か電池のとき。いまは AC 電源なので、確認用に電池の扱いにして省エネにする
                mo.onBattery = true
                require(mo.eco && fx.hearts(sparkle: false) == 0, "fx21: 省エネ中は出ない")
                mo.onBattery = false; defaults.set(false, forKey: "petEco"); refreshAppearance()
                hidePet(minutes: 5)
                require(mo.concealed && fx.hearts(sparkle: false) == 0, "fx21: 隠れている間は出ない")
                revealPet()
                defaults.set(false, forKey: "fxDecor")
                require(fx.hearts(sparkle: false) == 0, "fx21: 設定 fxDecor をオフにすると出ない")
                defaults.set(true, forKey: "fxDecor")
                require(fx.hearts(sparkle: false) >= 2, "fx21: 戻すとまた出る")
                fx.clear()
            }

            // ===== 案 26 長い作業が終わったら紙吹雪 =====
            var clock = 5_000_000.0
            step(0.1) { [self] in
                fx.now = { clock }
                defaults.removeObject(forKey: "fxConfetti")
                require(!quiet.holding, "fx26: 邪魔しないモード中ではない（前提）")
                signals.inject("work", session: "fx-long")
                clock += 75
                signals.inject("done", text: "長い作業が終わりました。", session: "fx-long")
                require(fx.activeCount >= 20 && fx.confettiToday == 1, "fx26: 75 秒の作業の完了で紙吹雪の節点が出る（\(fx.activeCount) 個・今日 \(fx.confettiToday) 回）")
            }
            var confShots: [CGImage] = []
            func colorful(_ r: Int, _ g: Int, _ b: Int) -> Bool { max(r, g, b) - min(r, g, b) > 90 && max(r, g, b) > 200 }
            var confColor = 0
            step(0.35) { [self] in
                if let s = snap() { confShots.append(s); confColor = max(confColor, count(s, colorful)) }
                require(confColor >= 40, "fx26: 画像に紙吹雪が写っている（色のついた画素 \(confColor)）")
            }
            step(0.4) { [self] in if let s = snap() { confShots.append(s) } }
            step(1.2) { [self] in
                require(fx.activeCount == 0 && fx.nodeCount == 0, "fx26: 1.5 秒のあと紙吹雪が消えている")
                if let s = snap() { confShots.append(s) }
                save(confShots, "confetti")
                let before = fx.confettiToday
                signals.inject("work", session: "fx-short"); clock += 20
                signals.inject("done", session: "fx-short")
                require(fx.activeCount == 0 && fx.confettiToday == before, "fx26: 20 秒の作業では出ない")
                signals.inject("work", session: "fx-fail"); clock += 300
                signals.inject("failed", session: "fx-fail")
                require(fx.activeCount == 0 && fx.confettiToday == before, "fx26: 失敗では出ない")
                signals.inject("done", session: "fx-nowork")
                require(fx.activeCount == 0 && fx.confettiToday == before, "fx26: 始まりが分からない完了（work なし）では出ない")
                signals.inject("work", session: "fx-idle"); signals.inject("idle", session: "fx-idle"); clock += 300
                signals.inject("done", session: "fx-idle")
                require(fx.activeCount == 0 && fx.confettiToday == before, "fx26: idle で作業をやめたあとの完了では出ない")
                for i in 0..<12 {
                    fx.clear()
                    signals.inject("work", session: "fx-many\(i)"); clock += 61
                    signals.inject("done", session: "fx-many\(i)")
                }
                require(fx.confettiToday == 10, "fx26: 1 日 10 回まで（今日 \(fx.confettiToday) 回）")
                fx.clear()
                // 出してはいけないとき（じっとしている）は数えない
                defaults.set(true, forKey: "fxConfetti.test"); defaults.removeObject(forKey: "fxConfetti.test")
                defaults.removeObject(forKey: "fxConfetti")
                defaults.set(true, forKey: "petStill"); refreshAppearance()
                signals.inject("work", session: "fx-still"); clock += 90
                signals.inject("done", session: "fx-still")
                require(fx.activeCount == 0 && fx.confettiToday == 0, "fx26: じっとしている設定では出ず、回数も数えない")
                defaults.set(false, forKey: "petStill"); refreshAppearance()
                defaults.set(Data("こわれた".utf8), forKey: "fxConfetti")
                signals.inject("work", session: "fx-broken"); clock += 90
                signals.inject("done", session: "fx-broken")
                require(fx.confettiToday == 1 && defaults.data(forKey: "fxConfetti.broken") == Data("こわれた".utf8), "fx26: 壊れた保存は退避して数え直す")
                fx.clear()
            }

            // ===== 案 22 頭の上のマーク =====
            var markShots: [CGImage] = []
            step(0.2) { [self] in
                quiet.zoomRunning = { false }
                quiet.call.forced = true; quiet.refreshNow()
            }
            step(0.7) { [self] in
                require(quiet.holding && quiet.reason == "通話中", "fx22: 邪魔しないモード（通話中を外から与えた）になった")
                require(quiet.pendingCount == 0 && !fx.showing.exclaim, "fx22: 預かりが 0 のあいだは「！」は出ない")
                speak("預かりのテスト", hold: 5)
                require(quiet.pendingCount == 1 && fx.showing.exclaim, "fx22: 知らせを預かると「！」が出る")
                let base = scene.headPoint(row: 0, col: 0)
                print("LIVE ！の位置は頭の右上（頭 \(base)）。節点", fx.nodeCount)
            }
            step(0.45) { [self] in
                if let s = snap() { markShots.append(s) }
                require(fx.showing.exclaim, "fx22: 預かっている間は出たまま")
                fx.sweat()
                require(fx.showing.sweat && fx.showing.exclaim, "fx22: Mac が重い（sweat）で汗も出る（「！」と同時）")
            }
            step(0.45) { [self] in
                if let s = snap() {
                    markShots.append(s)
                    let orange = count(s) { r, g, b in r > 220 && g > 80 && g < 130 && b < 100 }
                    let blue = count(s) { r, g, b in b > 230 && g > 160 && r < 140 }
                    require(orange >= 30 && blue >= 10, "fx22: 画像に「！」（橙 \(orange) 画素）と汗（水色 \(blue) 画素）が写っている")
                }
                require(!hasFrameHooks, "fx22: 出し終えたマークは止まった絵（frame hook を使わない）")
                save(markShots, "marks")
                quiet.call.forced = false; quiet.refreshNow()
            }
            step(0.7) { [self] in
                require(!quiet.holding && !fx.showing.exclaim, "fx22: 邪魔しないモードが終わると「！」が消える")
            }
            step(1.2) { [self] in
                require(quiet.pendingCount == 0 && !fx.showing.exclaim, "fx22: 預かりをまとめて出して 0 になっても出ない")
                require(fx.showing.sweat, "fx22: 汗は 30 秒のあいだ残る")
                fx.sweat(seconds: 0.5)
            }
            step(0.8) { [self] in
                require(!fx.showing.sweat, "fx22: 汗は期限で消える（sweat(seconds: 0.5) の 0.8 秒後）")
                fx.sweat()
                defaults.set(true, forKey: "petStill"); refreshAppearance(); fx.refreshMarks()
                require(!fx.showing.sweat && !fx.showing.exclaim, "fx22: じっとしている設定にするとマークも消える")
                defaults.set(false, forKey: "petStill"); refreshAppearance(); fx.refreshMarks()
                require(fx.showing.sweat, "fx22: 戻すと（期限内なら）また出る")
                fx.clear()
            }

            step(0.2) {
                print("TIME-APP 確認用アプリの動いた時間", String(format: "%.1f", Date().timeIntervalSince(started)), "秒")
                print("OK live-fx"); exit(0)
            }
