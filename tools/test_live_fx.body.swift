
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
                require(!windowVisible() || heartPink - basePink >= px(25), "fx21: 画像にハートが写っている（桃色の画素 \(heartPink)、飾りなしでは \(basePink)）")
            }
            step(0.3) { [self] in if let s = snap() { heartShots.append(s); heartPink = max(heartPink, count(s, pink)) } }
            step(1.4) { [self] in
                require(fx.activeCount == 0 && fx.nodeCount == 0, "fx21: 2 秒後には飾りの節点が消えている")
                require(!hasFrameHooks && !isAnimating("fx.rate"), "fx21: 終わったら frame hook も外れている")
                if let s = snap() { heartShots.append(s); require(count(s, pink) <= basePink + 40, "fx21: 消えたあとの画像に桃色が増えて残らない（\(count(s, pink))、飾りなしでは \(basePink)）") }
                save(heartShots, "hearts")
            }
            var pauses0 = 0
            step(0.1) { [self] in bubble.hide() }                                  // 起動のあいさつが遅れて出ている（16 コマの絵など）ことがあるので、ここでも消しておく
            step(0.6) { [self] in
                print("LIVE 描き続ける理由", idle.busyNow(), "enabled", idle.enabled, "止めた回数", idle.pauseCount)
                if bubble.isVisible { print("LIVE 出ている吹き出し：", bubble.bubble.full, "showing", bubble.showing) }
                require(idle.enabled && !idle.busyNow().any, "fx21: 飾りが消えたあとは、描き続ける理由が何も残っていない（止まれる状態）")
                pauses0 = idle.pauseCount
            }
            step(3.0) { [self] in                                                  // 止まるまでの待ちに余裕を持たせる（0.9 秒では、1 秒に 1 回の取りこぼしの保険の描画と重なって落ちることがある）
                let vis = panel.occlusionState.contains(.visible), disp = CGDisplayIsAsleep(CGMainDisplayID()) == 0
                print("LIVE 窓が見えている（occlusion）", vis, "・画面が点いている", disp, "・paused", idle.paused, "・view.isPaused", view.isPaused, "・描いた回数", frameCount, "・止めた/起こした", idle.pauseCount, idle.wakeCount)
                if !vis || !disp { print("SKIP fx21: 窓が隠れている・画面が消えている間は SpriteKit の描画が来ないので、止まる確認は飛ばす") }
                else { require(idle.paused || idle.pauseCount > pauses0, "fx21: 飾りが消えたあと、また止まっている間は描かないに戻って実際に止まる（止まっている \(idle.paused)・止めた回数 \(pauses0) → \(idle.pauseCount)・描き続ける理由 \(idle.busyNow())）") }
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
                require(!windowVisible() || confColor >= px(40), "fx26: 画像に紙吹雪が写っている（色のついた画素 \(confColor)）")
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
                signals.inject("work", session: "fx-wait"); clock += 5
                signals.inject("waiting", session: "fx-wait"); clock += 120                       // 許可待ちが 2 分続いた
                signals.inject("done", session: "fx-wait")
                require(fx.activeCount == 0 && fx.confettiToday == before, "fx26: 5 秒の作業のあと 2 分の許可待ちが続いて完了しても出ない（待った時間は作業に入れない）")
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
                    require(orange >= px(30) && blue >= px(10), "fx22: 画像に「！」（橙 \(orange) 画素）と汗（水色 \(blue) 画素）が写っている")
                }
                require(!hasFrameHooks, "fx22: 出し終えたマークは止まった絵（frame hook を使わない。粒 \(fx.activeCount)・音楽 \(music.swaying)・perch \(perch.inFlight)）")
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

            // ===== 案 27 季節の小物 =====
            func day(_ m: Int, _ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: m, day: d, hour: 12))! }
            func red(_ r: Int, _ g: Int, _ b: Int) -> Bool { r > 180 && g < 80 && b < 90 }
            func gold(_ r: Int, _ g: Int, _ b: Int) -> Bool { r > 235 && g > 170 && g < 215 && b < 80 }
            func green(_ r: Int, _ g: Int, _ b: Int) -> Bool { r < 70 && g > 100 && g < 165 && b < 95 }
            var seasonShots: [CGImage] = [], newyearShots: [CGImage] = []
            var hatBase = 0, goldBase = 0, greenBase = 0, hatPosIdle = CGPoint.zero
            let colStep = scene.sheet.cols / 8                          // 8 コマの絵は 1、16 コマの絵は 2（動きの同じ位置のコマを選ぶ）
            /// 絵の (行, 8 コマ換算の列) を貼って小物を置き直し、すぐ撮る（アニメの途中に左右されない）
            func cellShot(_ r: Int, _ c: Int) -> CGImage? {
                let col = min(c * colStep, scene.sheet.cols - 1)
                scene.body.texture = scene.sheet.frames[r][col]
                season.place(row: r, col: col)
                return snap()
            }
            // 待機・右へ歩き 2・左へ歩き 2・手を振る・跳ぶ（頭が窓のてっぺんに近いコマ）
            let shotCells: [(Int, Int)] = [(0, 0), (1, 1), (1, 5), (2, 2), (2, 6), (3, 1), (4, 2)]
            step(0.1) { [self] in
                scene.play(.idle)
                season.dateOverride = day(6, 1)                    // 今日（実際の日付）が 12 月なら、すでに帽子が付いている。まず外して基準の画像を撮る
                require(season.refresh() == .none && season.node == nil, "fx27: 6/1 は何も付けない（基準）")
            }
            step(0.25) { [self] in
                if let s = snap() { hatBase = count(s, red); goldBase = count(s, gold); greenBase = count(s, green) }
                season.dateOverride = day(12, 10)
                require(season.refresh() == .santaHat && season.node?.parent === scene.body, "fx27: 12/10 にサンタ帽が body の子として付く")
                hatPosIdle = season.node?.position ?? .zero
                // すべてのコマで、帽子の大きさが以前の 6〜7 割・白い縁が髪のてっぺんの少し下（頭の高さの 1〜2 割）・窓の中に収まる
                var bad: [String] = [], checked = 0, tall: [String] = [], drops: [CGFloat] = []
                let W = scene.petSize.width, H = scene.petSize.height, k = W / 138
                for r in 0..<scene.sheet.rows { for c in 0..<scene.sheet.cols {
                    season.place(row: r, col: c)
                    guard let n = season.node else { continue }
                    let head = scene.headPoint(row: r, col: c), f = n.calculateAccumulatedFrame()
                    checked += 1
                    let fits = head.y - SeasonBox.hatSink * k + SeasonBox.hatH * k <= H - 1
                    let drop = head.y - (n.position.y + CGFloat(SeasonLogic.hatBrimTop * SeasonLogic.hatScale) * k)      // 白い縁（中ほどの上端）が、髪のてっぺんより下がっている量
                    let want = CGFloat(SeasonLogic.hatBrimDrop) * k
                    // 頭のてっぺんの近く：底が頭のてっぺんより上にならない。収まるコマでは窓の中に収まり、縁は決めた深さ。収まらないコマは深く（最大 8pt）下げる
                    if f.minX < -W / 2 || f.maxX > W / 2 || f.minY > head.y || f.minY < head.y - 34 * k || (fits && f.maxY > H) { bad.append("\(r),\(c) head \(head) frame \(f)") }
                    if fits ? abs(drop - want) > 0.01 : (drop < want - 0.01 || drop > want + 8 * k + 0.01) { bad.append("縁の深さ \(r),\(c) drop \(drop) want \(want)") }
                    if f.width < 0.55 * 64 * k || f.width > 0.8 * 64 * k { bad.append("帽子の幅 \(r),\(c) \(f.width)") }       // 以前は幅 64
                    if drop / (CGFloat(SeasonLogic.headHeightRef) * k) < 0.1 || drop / (CGFloat(SeasonLogic.headHeightRef) * k) > 0.4 { bad.append("縁の深さの割合 \(r),\(c) \(drop)") }
                    drops.append(drop)
                    if !fits { tall.append("\(r),\(c)") }
                } }
                print("LIVE 頭が窓のてっぺんに近く、帽子の上が少し切れるコマ", tall)
                print("LIVE 白い縁の深さ（髪のてっぺんから。頭の高さ \(SeasonLogic.headHeightRef) の 1〜2 割＝\(SeasonLogic.headHeightRef * 0.1)〜\(SeasonLogic.headHeightRef * 0.2) pt）", drops.min() ?? 0, "〜", drops.max() ?? 0)
                if !bad.isEmpty { print("LIVE はみ出した・離れた帽子", bad.prefix(5)) }
                require(checked == scene.sheet.rows * scene.sheet.cols && bad.isEmpty, "fx27: 全 \(checked) コマで帽子の大きさ・白い縁の深さ・窓の中への収まりが決めたとおり（外れ \(bad.count)）")
                season.place()
            }
            step(0.3) { [self] in
                if let s = snap() {
                    let n = count(s, red)
                    require(n - hatBase >= px(100), "fx27: 画像に赤い帽子が写っている（赤い画素 \(n)、帽子なしでは \(hatBase)）")
                }
                // 帽子の画像：待機・右へ歩き・左へ歩き・手を振る・跳ぶ（8 コマの絵でも 16 コマの絵でも同じ位置のコマ）
                for (r, c) in shotCells { if let s = cellShot(r, c) { seasonShots.append(s) } }
                require(seasonShots.count == shotCells.count, "fx27: 帽子の画像を撮れた（\(seasonShots.count)/\(shotCells.count) コマ）")
                scene.play(.right)
            }
            step(0.22) { [self] in
                let p = season.node?.position ?? .zero
                print("LIVE 歩き（右）の頭に合わせた帽子の位置", p, "（待機では \(hatPosIdle)）")
                require(season.node?.parent === scene.body, "fx27: 歩きの絵でも帽子は付いたまま")
                scene.play(.idle)
                // しめ飾り
                season.dateOverride = day(12, 31)
                require(season.refresh() == .shimenawa, "fx27: 12/31 はしめ飾りに替わる")
            }
            step(0.3) { [self] in
                let W = scene.petSize.width, H = scene.petSize.height, k = W / 138
                if let s = cellShot(0, 0) {
                    let nRed = count(s, red), nGold = count(s, gold), nGreen = count(s, green)
                    print("LIVE しめ飾りの画素：赤 \(nRed)（基準 \(hatBase)）・金 \(nGold)（基準 \(goldBase)）・緑 \(nGreen)（基準 \(greenBase)）")
                    require(nRed - hatBase >= px(50), "fx27: 画像にしめ飾りの紅白の縄・水引（赤）が写っている（\(nRed - hatBase) 画素）")
                    require(nGold - goldBase >= px(4), "fx27: 画像に金の結び目が写っている（\(nGold - goldBase) 画素）")
                    require(nGreen - greenBase >= px(12), "fx27: 画像に松（緑）が写っている（\(nGreen - greenBase) 画素）")
                }
                // 全コマで、しめ飾りが髪の右上・大きさは頭の 1/4 ほど（幅 約 24・高さ 約 32）・窓の中
                var bad: [String] = [], clipped: [String] = []
                for r in 0..<scene.sheet.rows { for c in 0..<scene.sheet.cols {
                    season.place(row: r, col: c)
                    guard let n = season.node else { continue }
                    let head = scene.headPoint(row: r, col: c), f = n.calculateAccumulatedFrame()
                    let fits = head.y - 7 * k + SeasonBox.shimenawaTop * k <= H - 1          // 頭が窓のてっぺんに近いコマ（跳ぶ）は、松の先が少し切れるのを許す（下げるのは 3pt までなので、収まらない分）
                    if !fits { clipped.append("\(r),\(c)") }
                    var shides: [SKNode] = []; n.enumerateChildNodes(withName: "shide") { c, _ in shides.append(c) }
                    if shides.count != 2 || shides.contains(where: { $0.isHidden == fits }) { bad.append("紙垂 \(r),\(c)：\(shides.count) 枚・隠れている \(shides.map { $0.isHidden })・収まる \(fits)") }      // 収まらないコマだけ紙垂を隠す（前髪にかからない）
                    if f.minX < -W / 2 || f.maxX > W / 2 || f.maxY > (fits ? H : H + 10 * k) || f.minY < 0 { bad.append("窓の外 \(r),\(c) frame \(f)") }
                    if f.width < 16 * k || f.width > 34 * k || f.height < 24 * k || f.height > 47 * k { bad.append("大きさ \(r),\(c) \(f.size)") }
                    if abs(f.midX - head.x) > 26 * k || f.midY < head.y - 22 * k || f.midY > head.y + 2 * k { bad.append("頭から離れている \(r),\(c) mid \(f.midX),\(f.midY) head \(head)") }
                } }
                print("LIVE 松の先が少し切れるコマ", clipped)
                if !bad.isEmpty { print("LIVE 外れたしめ飾り", bad.prefix(5)) }
                require(bad.isEmpty, "fx27: 全コマでしめ飾りが髪の右上・頭の 1/4 ほどの大きさ・窓の中（外れ \(bad.count)）")
                for (r, c) in shotCells { if let s = cellShot(r, c) { newyearShots.append(s) } }
                require(newyearShots.count == shotCells.count, "fx27: 新年の画像を撮れた（\(newyearShots.count)/\(shotCells.count) コマ）")
                save(newyearShots, "newyear")
                scene.play(.idle)
                season.dateOverride = day(1, 7); require(season.refresh() == .shimenawa, "fx27: 1/7 はまだしめ飾り")
                season.dateOverride = day(1, 8); require(season.refresh() == .none && season.node == nil, "fx27: 1/8 は何も付けない")
                season.dateOverride = day(12, 25); require(season.refresh() == .santaHat, "fx27: 12/25 はサンタ帽")
                season.dateOverride = day(12, 26); require(season.refresh() == .shimenawa, "fx27: 12/26 はしめ飾り")
                season.dateOverride = day(11, 30); require(season.refresh() == .none, "fx27: 11/30 は何も付けない")
                season.dateOverride = day(12, 10); require(season.refresh() == .santaHat, "fx27: 12/10 でサンタ帽に戻す")
                defaults.set(false, forKey: "seasonal"); require(season.refresh() == .none && season.node == nil, "fx27: 設定 seasonal をオフにすると外れる")
                defaults.set(true, forKey: "seasonal"); require(season.refresh() == .santaHat, "fx27: オンに戻すと付く")
                // 動かない小物は、じっとしている・省エネでも出す（動く桜の花びらは出さない）
                defaults.set(true, forKey: "petStill"); refreshAppearance()
                require(mo.reduced && season.refresh() == .santaHat && season.node?.parent === scene.body, "fx27: じっとしている設定でも帽子は付いたまま")
                defaults.set(false, forKey: "seasonal"); require(season.refresh() == .none, "fx27: じっとしていても、設定 seasonal をオフにすれば外れる")
                defaults.set(true, forKey: "seasonal"); require(season.refresh() == .santaHat, "fx27: じっとしている最中でも、新しく付けられる")
                season.dateOverride = day(12, 31); require(season.refresh() == .shimenawa, "fx27: じっとしていても、しめ飾りに替えられる")
                season.dateOverride = day(12, 10); require(season.refresh() == .santaHat, "fx27: じっとしている最中の帽子に戻す")
                defaults.set(false, forKey: "petStill"); refreshAppearance()
                defaults.set(true, forKey: "petEco"); defaults.set(true, forKey: "petEcoBattery"); refreshAppearance(); mo.onBattery = true
                require(mo.eco && season.refresh() == .santaHat && season.node != nil, "fx27: 省エネ中でも帽子は付いたまま")
                season.node?.removeFromParent(); season.dateOverride = day(6, 1); _ = season.refresh(); season.dateOverride = day(12, 10)
                require(season.refresh() == .santaHat && season.node != nil, "fx27: 省エネ中でも新しく付けられる")
                mo.onBattery = false; defaults.set(false, forKey: "petEco"); refreshAppearance()
                hidePet(minutes: 5); require(season.refresh() == .none, "fx27: 隠れている間は付けない"); revealPet()
                require(season.refresh() == .santaHat, "fx27: 戻ると付く")
                // 桜の花びら（3/20〜4/15）。動く飾りなので、じっとしているときは出さない
                season.dateOverride = day(4, 1); require(season.refresh() == .none, "fx27: 4/1 に帽子もしめ飾りも付けない")
                fx.clear()
                defaults.set(true, forKey: "petStill"); refreshAppearance()
                season.tickPetals()
                require(fx.activeCount == 0, "fx27: じっとしている設定では花びらは出さない（動く飾り）")
                defaults.set(false, forKey: "petStill"); refreshAppearance()
                season.tickPetals()
                let n1 = fx.activeCount
                require(n1 >= 1 && n1 <= 2, "fx27: 桜の季節の最初の見直しで花びらが 1〜2 枚出る（\(n1) 枚）")
                season.tickPetals()
                require(fx.activeCount == n1, "fx27: 続けて見直しても増えない（1 分に 1 回ほど）")
                require(hasFrameHooks, "fx27: 花びらが舞っている間は描き続ける（frame hook）")
            }
            step(0.9) { [self] in
                if let s = snap() { seasonShots.append(s) }
                save(seasonShots, "season")
                fx.clear()
                season.dateOverride = day(6, 1); season.tickPetals()
                require(fx.activeCount == 0, "fx27: 桜の季節でなければ花びらは出ない")
                season.dateOverride = nil
            }

            step(0.2) {
                print("TIME-APP 確認用アプリの動いた時間", String(format: "%.1f", Date().timeIntervalSince(started)), "秒")
                print("OK live-fx"); exit(0)
            }
