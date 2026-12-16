            let tStartAll = Date()
            // ---- 確認用の道具（実際のマウスは動かさない。位置・時刻は関数に与える）----
            func wait(_ s: Double) { let end = Date().addingTimeInterval(s); while Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) } }
            func waitUntil(_ s: Double, _ c: () -> Bool) -> Bool {
                let end = Date().addingTimeInterval(s)
                while Date() < end { if c() { return true }; RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
                return c()
            }
            func allItems(_ m: NSMenu) -> [NSMenuItem] { m.items.flatMap { [$0] + ($0.submenu.map(allItems) ?? []) } }
            func titles() -> [String] { allItems(makeMenu()).map { $0.title } }
            func keepList() -> [Keep] { KeepLogic.decode(defaults.data(forKey: "keeps")).keeps }
            let live = CGDisplayIsAsleep(CGMainDisplayID()) == 0
            print(live ? "DISPLAY 画面は点いている" : "DISPLAY 画面はスリープ中（描画は来ない。scene.update を自分で呼んで進める）")
            func quiet() {
                bubble.hide(); bubble.orderOut(nil); hover.cancel()
                scene.play(.idle)
                scene.pet.enumerateChildNodes(withName: "*") { n, _ in n.removeAllActions() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            func settle(_ max: Double = 3) -> Bool {            // 描画を止めた状態まで進める（画面がスリープでも scene.update を自分で呼ぶ）
                let end = Date().addingTimeInterval(max)
                while Date() < end {
                    if idle.paused && view.isPaused { return true }
                    if !view.isPaused { scene.update(CACurrentMediaTime()) }
                    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
                }
                return idle.paused && view.isPaused
            }
            func bodyAndClear() -> (body: CGPoint, clear: CGPoint)? {
                let k = petSize.height / petHeight, pf = petFrame
                var b: CGPoint?, c: CGPoint?
                // 体の点は、まわり（上下左右 6pt）も体の「内側」から、体の真ん中に近いものを選ぶ（待機のコマが替わっても外れにくい）
                var best = CGFloat.greatestFiniteMagnitude
                let pw0 = petHeight * 192 / 208
                for iy in stride(from: 4, to: Int(petHeight), by: 6) { for ix in stride(from: 4, to: Int(pw0), by: 6) {
                    let lp = CGPoint(x: CGFloat(ix), y: CGFloat(iy))
                    let p = CGPoint(x: pf.minX + lp.x * k, y: pf.minY + lp.y * k)
                    if scene.hits(lp) {
                        let inner = [(-6, 0), (6, 0), (0, -6), (0, 6), (-12, 0), (12, 0), (0, -12), (0, 12)].allSatisfy { scene.hits(CGPoint(x: lp.x + CGFloat($0.0), y: lp.y + CGFloat($0.1))) }
                        let d = hypot(lp.x - pw0 / 2, lp.y - petHeight * 0.45)
                        if inner && d < best { best = d; b = p }
                    } else if c == nil { c = p }
                } }
                guard let b, let c else { return nil }
                return (b, c)
            }
            idleTimer?.invalidate(); chatTimer?.invalidate()        // ひとりでに歩き出したり話したりして、位置が動かないように（4 秒おきの散歩の抽選で、位置を決めた確認が時々外れていた。perf の確認用アプリと同じ）
            let support = DeskpetPaths.support
            require(support.path.contains("deskpet-check"), "support dir is the temp dir")
            guard let scr = petScreen else { print("FAIL no screen"); exit(1) }
            let vis = scr.visibleFrame, pw = petSize.width, ph = petSize.height
            let model = studio.model
            model.set("petEco", false)                              // 省エネ（電池・低電力）で傾きが止まらないように、試験のあいだだけ
            require(!mo.reduced, "前提：動きを減らす設定ではない")
            require(StudioPrefs.defaultValues["petToss"] as? Bool == true && StudioPrefs.defaultValues["petPeek"] as? Bool == false && StudioPrefs.defaultValues["hoverInfo"] as? Bool == true, "既定値：投げる・ホバーはオン、ひょっこり（petPeek）だけオフ（touch-5）")
            require(defaults.object(forKey: "petToss") == nil && defaults.object(forKey: "petPeek") == nil && defaults.object(forKey: "hoverInfo") == nil, "前提：3 つとも設定は何も書かれていない（既定のまま動くか確かめる）")
            require(toss.enabled && hover.enabled && !peek.enabled, "既定のままの動き：toss・hover は有効、peek は無効（コードが読む既定が、設定画面の既定と同じ）")
            movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY)); quiet()

            // ================= 案 16 文字をキャラに落としてキープ =================
            final class FakeDrag: NSObject, NSDraggingInfo {
                let pb: NSPasteboard
                init(_ pb: NSPasteboard) { self.pb = pb }
                var draggingDestinationWindow: NSWindow? { nil }
                var draggingSourceOperationMask: NSDragOperation { .copy }
                var draggingLocation: NSPoint { .zero }
                var draggedImageLocation: NSPoint { .zero }
                var draggedImage: NSImage? { nil }
                var draggingPasteboard: NSPasteboard { pb }
                var draggingSource: Any? { nil }
                var draggingSequenceNumber: Int { 0 }
                var draggingFormation: NSDraggingFormation = .default
                var animatesToDestination = false
                var numberOfValidItemsForDrop = 1
                var springLoadingHighlight: NSSpringLoadingHighlight { .none }
                func slideDraggedImage(to screenPoint: NSPoint) {}
                func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
                func resetSpringLoading() {}
            }
            func newPB() -> NSPasteboard { NSPasteboard(name: NSPasteboard.Name("jp.ryo.deskpet.probe.drag.\(UUID().uuidString)")) }   // 利用者の本物のクリップボードは使わない
            require(view.registeredDraggedTypes.contains(.string) && view.registeredDraggedTypes.contains(.fileURL), "16 ドロップを受ける種類に文字とファイルが入っている")
            require(view.onDropText != nil, "16 touchStart が文字のドロップの口をつないだ")
            require(keepList().isEmpty, "16 試験の前：キープは空（確認用アプリの別の保存先）")
            let secret = "ひみつの合言葉 hunter2 です"
            let pbText = newPB(); pbText.clearContents(); pbText.setString(secret, forType: .string)
            let dText = FakeDrag(pbText)
            require(view.draggingEntered(dText) == .copy && view.draggingUpdated(dText) == .copy, "16 文字だけのドロップは受ける（.copy）")
            require(view.performDragOperation(dText), "16 文字のドロップが受け付けられた")
            require(waitUntil(1.0) { keepList().count == 1 }, "16 キープが 1 件増えた")
            require(keepList().first?.text == secret, "16 保存された文字は落とした文字そのまま")
            require(bubble.bubble.full == "キープしました。暗号化はしないので、パスワードは入れないでくださいね。", "16 初回は「暗号化はしない」まで言う")
            let inboxItems: [String] = makeMenu().items.first { $0.title.hasPrefix("通知履歴") }?.submenu?.items.map { $0.title } ?? []
            require(!inboxItems.isEmpty && inboxItems.contains { $0.contains("キープしました。") }, "16 前提：通知履歴のメニューに「キープしました。」が記録されている（\(inboxItems.count) 件）")
            require(!bubble.bubble.full.contains("hunter2") && !inboxItems.contains { $0.contains("hunter2") }, "16 吹き出しにも通知履歴にも落とした文字は出ない（キープのメニューには出る＝保存した文字なので）")
            require(defaults.bool(forKey: TextDropBox.noticedKey), "16 「言った」印が付いた")
            _ = textDrop.handle("2 つ目\n複数行のまま\n保存")
            require(keepList().count == 2 && keepList()[1].text == "2 つ目\n複数行のまま\n保存", "16 複数行のまま 2 件目")
            require(bubble.bubble.full == "キープしました。", "16 2 回目からは「キープしました。」だけ")
            let before = keepList().count
            require(textDrop.handle(String(repeating: "あ", count: 501)) == .tooLong && keepList().count == before, "16 501 字は足されない（切って足したりしない）")
            require(bubble.bubble.full == "長すぎるので、キープできませんでした（500 字まで）。", "16 長すぎる文言")
            require(textDrop.handle(" \n  \n") == .empty && keepList().count == before, "16 空白だけは足されない")
            // 巨大な文字（200KB 超）は、String にして主スレッドで受ける前に、データの大きさを見て断る（touch-8）
            let pbBig = newPB(); pbBig.clearContents(); pbBig.setString(String(repeating: "あ", count: 100_000), forType: .string)      // UTF-8 で 300KB
            let bigBytes = pbBig.data(forType: .string)?.count ?? 0
            require(bigBytes > TextDropLogic.maxBytes && view.onDropTextTooLarge != nil, "16 前提：巨大な文字のデータは 200KB を超えている（\(bigBytes) バイト）・断る口が touchStart でつながっている")
            var gotBig: [String] = []; let savedText = view.onDropText, bigBefore = keepList().count
            view.onDropText = { gotBig.append($0) }
            require(view.performDragOperation(FakeDrag(pbBig)), "16 巨大な文字のドロップは受け付けて、断る")
            require(waitUntil(1.0) { bubble.bubble.full == "長すぎるので、キープできませんでした（500 字まで）。" }, "16 巨大な文字には「長すぎる」と返す")
            wait(0.1)
            require(gotBig.isEmpty && keepList().count == bigBefore, "16 巨大な文字は String にして文字の口へ渡さない（読まずに断った）・キープも増えない")
            view.onDropText = savedText; pbBig.releaseGlobally()
            for i in 3...7 { _ = textDrop.handle("メモ \(i)") }
            require(keepList().count == 7, "16 7 個まで足せた")
            require(textDrop.handle("8 個目") == .full && keepList().count == 7, "16 7 個いっぱいなら足されない")
            require(bubble.bubble.full.hasPrefix("キープがいっぱいです"), "16 いっぱいの文言")
            require(!keepList().contains { $0.text.contains("8 個目") }, "16 いっぱいのときに落とした文字は保存されていない（古いものも消えない）")
            // ファイルが入っているドロップは今まで通りファイルとして扱う（文字としては扱わない）
            let pbFile = newPB(); pbFile.clearContents(); pbFile.writeObjects([URL(fileURLWithPath: "/tmp/deskpet-probe-not-exist.txt") as NSURL]); pbFile.setString("/tmp/deskpet-probe-not-exist.txt", forType: .string)
            var gotFiles: [URL] = [], gotText: [String] = []
            let origDrop = view.onDrop, origText = view.onDropText
            view.onDrop = { gotFiles = $0 }; view.onDropText = { gotText.append($0) }
            require(view.draggingEntered(FakeDrag(pbFile)) == .copy && view.performDragOperation(FakeDrag(pbFile)), "16 ファイル（と名前の文字）のドロップは受ける")
            require(waitUntil(1.0) { !gotFiles.isEmpty } && gotFiles.count == 1 && gotText.isEmpty, "16 ファイルは今まで通りファイルの口へ（文字の口には来ない）")
            view.onDrop = origDrop; view.onDropText = origText
            let pbOther = newPB(); pbOther.clearContents(); pbOther.setData(Data([1, 2, 3]), forType: NSPasteboard.PasteboardType("jp.ryo.deskpet.probe.other"))
            require(view.draggingEntered(FakeDrag(pbOther)) == [] && !view.performDragOperation(FakeDrag(pbOther)), "16 文字もファイルも無いドロップは受けない")
            for p in [pbText, pbFile, pbOther] { p.releaseGlobally() }
            defaults.removeObject(forKey: "keeps"); defaults.removeObject(forKey: TextDropBox.noticedKey); quiet()

            // ================= perf-1 描画を止めている間も、体の上のマウスの動きが届く =================
            require(idle.enabled && idle.monitorCount == 2, "perf-1 マウスの監視は 2 つ（他アプリ宛ての global と local）")
            require(panel.acceptsMouseMovedEvents, "perf-1 窓が mouseMoved を受ける設定（acceptsMouseMovedEvents）")
            let ta = view.trackingAreas.first { $0.owner === view }                  // 起動のあと自分では呼ばずに、もう入っていること
            require(ta != nil && ta!.options.contains(.mouseMoved) && ta!.options.contains(.mouseEnteredAndExited) && ta!.options.contains(.activeAlways) && ta!.options.contains(.inVisibleRect), "perf-1 PetView に tracking area（mouseMoved・出入り・activeAlways・inVisibleRect）")
            gazeOn = false                                          // 目で追う範囲に入ると起こしてしまうので、止まったまま確かめるあいだだけ切る
            quiet()
            require(settle(), "perf-1 描画を止めた状態にできた（idle.paused && view.isPaused）")
            guard let pts = bodyAndClear() else { print("FAIL perf-1 体と透明な点"); exit(1) }
            let farAway = CGPoint(x: petFrame.maxX + 400, y: petFrame.maxY + 400)
            panel.ignoresMouseEvents = true
            idle.pointerStep(at: pts.body)
            require(!panel.ignoresMouseEvents && idle.paused && view.isPaused, "perf-1 描画が止まったまま、体の上で ignoresMouseEvents が false になった")
            idle.pointerStep(at: pts.clear)
            require(panel.ignoresMouseEvents && idle.paused && view.isPaused, "perf-1 描画が止まったまま、枠の中の透明な所で true に戻った")
            idle.pointerStep(at: pts.body); require(!panel.ignoresMouseEvents && idle.paused, "perf-1 体に戻ると false（止まったまま）")
            idle.pointerStep(at: farAway); require(panel.ignoresMouseEvents && idle.paused, "perf-1 遠くでは true（止まったまま）")
            // 体の上の mouseMoved / 出入りが、IdleGovernor の判定（pointerStep）へ届く
            func ev(_ t: NSEvent.EventType) -> NSEvent {
                if t == .mouseMoved { return NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)! }
                return NSEvent.enterExitEvent(with: t, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
            }
            wait(0.03); let n0 = idle.pointerSteps
            view.mouseMoved(with: ev(.mouseMoved)); require(idle.pointerSteps == n0 + 1, "perf-1 体の上の mouseMoved → IdleGovernor.pointerStep")
            wait(0.03); view.mouseEntered(with: ev(.mouseEntered)); require(idle.pointerSteps == n0 + 2, "perf-1 mouseEntered → pointerStep")
            wait(0.03); view.mouseExited(with: ev(.mouseExited)); require(idle.pointerSteps == n0 + 3, "perf-1 mouseExited → pointerStep")
            wait(0.03); let n1 = idle.pointerSteps
            idle.pointerEvent(); idle.pointerEvent(); require(idle.pointerSteps == n1 + 1, "perf-1 続けて来た動きは 60 回/秒までに間引く（入口は 1 つ）")
            // 監視のハンドラ（startMonitors が登録しているのと同じ名前つきの関数）が pointerStep へ届く（touch-3。空のハンドラに壊すと落ちる）
            wait(0.03); let g0 = idle.pointerSteps
            idle.globalHandler(ev(.mouseMoved)); require(idle.pointerSteps == g0 + 1, "perf-1 global 監視のハンドラ（他アプリ宛ての mouseMoved）→ pointerStep")
            wait(0.03); let l0 = idle.pointerSteps
            let echoed = idle.localHandler(ev(.mouseMoved)); require(echoed != nil && idle.pointerSteps == l0 + 1, "perf-1 local 監視のハンドラ → pointerStep（イベントはそのまま返す）")
            // 実際に NSApp.sendEvent で自分の窓宛ての mouseMoved を送る。PetView 側の道（onPointer）は外して、登録した local 監視だけで届くことを確かめる
            let savedOnPointer = view.onPointer; view.onPointer = nil
            wait(0.03); let s0 = idle.pointerSteps
            NSApp.sendEvent(ev(.mouseMoved)); require(idle.pointerSteps == s0 + 1, "perf-1 NSApp.sendEvent(mouseMoved) → 登録した local 監視のハンドラ → pointerStep（PetView の道は外した）")
            view.onPointer = savedOnPointer
            // 歩き終わり・起動時から上にある（イベントが来ない）：保険の描画のとき、マウスが近くなら近くのタイマーが起きる
            wait(0.15)
            let nearBefore = idle.nearTimerActive
            idle.frameEnd(mouse: pts.body)
            require(idle.nearTimerActive, "perf-1 保険の描画（frameEnd）のとき、マウスが体の上なら近くのタイマーが起きる（前：\(nearBefore)）")
            idle.pointerStep(at: pts.body)
            // 目で追う（オン）：体の近くで動くと描画を起こす（今まで通り）
            gazeOn = true; _ = settle()
            let gazeP = CGPoint(x: petFrame.midX + 40, y: petFrame.midY + 20)
            idle.pointerStep(at: gazeP)
            require(!idle.paused && !view.isPaused && idle.busyNow().pointer, "perf-1 目で追う（オン）：マウスが近くで動くと描画が起きる（保持が始まる）")
            // 動いていないマウスでは延ばさない（近くのタイマーが 30 回/秒で呼んでも、止まるのを邪魔しない）
            // 同じ位置で pointerStep を 6 回（0.1 秒おき・0.6 秒）呼ぶ。保持は 0.4 秒なので、延ばされなければ最後には切れている（touch-1。moved を常に true に壊すと落ちる）
            for _ in 0..<6 { wait(0.1); idle.pointerStep(at: gazeP) }
            require(!idle.busyNow().pointer, "perf-1 同じ位置で pointerStep を何度呼んでも、保持（0.4 秒）を延ばさない")
            idle.pointerStep(at: CGPoint(x: gazeP.x + 7, y: gazeP.y))
            require(idle.busyNow().pointer, "perf-1 位置が動いたときは保持が延びる（上の「延ばさない」と区別できる）")
            quiet(); _ = settle(4)
            require(idle.paused, "perf-1 マウスが動かなければ、近くのタイマーが呼んでも描画は止まる")
            require(!hasFrameHooks && !hasTweens, "perf-1 試験の後始末：毎フレームの登録・動きが残っていない")

            // ================= 案 19 のせるだけで今日の様子 =================
            hover.autoTick = false                                  // 時刻とマウスを与えて 1 回ずつ試すあいだは、描くたびの判定を止める
            quiet(); movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY))
            let today = StatsText.dayKey(Date())
            func setStats(_ d: StatsDay) { defaults.set(try! JSONEncoder().encode([d]), forKey: "stats"); stats.reload() }
            setStats(StatsDay(date: today, pomodoro: 2, task: 0, auto: 0, workSec: 4800, keys: 12345))
            hover.eventsProvider = { nil }                          // カレンダーはオフの想定
            guard let hp = bodyAndClear() else { print("FAIL 19 体の点"); exit(1) }
            let expected = "作業 1 時間 20 分・ポモドーロ 2 回・キーを打った回数 1.2 万回"
            var t0 = 5000.0
            func hv(_ m: CGPoint, _ dt: Double) { hover.tick(mouse: m, now: t0 + dt, schedule: false) }
            func freshHover() { hover.cancel(); t0 += 100 }
            hv(hp.body, 0); require(!hover.visible, "19 乗った瞬間は出ない")
            hv(hp.body, 0.99); require(!hover.visible, "19 0.99 秒では出ない")
            hv(hp.body, 1.0)
            require(hover.visible && hover.lastText == expected, "19 1 秒そのままで、小さな吹き出しに「\(expected)」")
            require(hover.shownCount == 1 && !bubble.isVisible, "19 通常の吹き出し（bubble）は使わない")
            let hf = hover.window.frame, pf19 = petFrame
            require(hover.window.ignoresMouseEvents && !hover.window.canBecomeKey && hover.window.isVisible, "19 吹き出しの窓はクリックを通し、フォーカスを奪わない")
            require(hf.minY >= pf19.minY + pf19.height * 0.7 && abs(hf.midX - pf19.midX) < 2, "19 吹き出しはキャラの頭の上（\(Int(hf.minY - pf19.minY)) pt 上）")
            require(!titles().contains { $0.contains("ポモドーロ 2 回") }, "19 通知履歴（inbox）には入っていない")
            hv(hp.body, 1.5); require(hover.visible && hover.shownCount == 1, "19 乗っている間は出し続ける（二重に出さない）")
            hv(farAway, 2.0); require(!hover.visible, "19 マウスが離れたら消える")
            freshHover(); hv(hp.body, 0); hv(CGPoint(x: hp.body.x + 3, y: hp.body.y + 2), 0.6); hv(hp.body, 1.0)
            require(hover.visible, "19 手ぶれ（数 pt）では数え直さない")
            freshHover(); hv(hp.body, 0)
            hv(CGPoint(x: hp.body.x + 40, y: hp.body.y), 0.8); hv(hp.body, 1.2); hv(CGPoint(x: hp.body.x + 40, y: hp.body.y), 1.8); hv(hp.body, 2.2)
            require(!hover.visible, "19 左右に往復している間（頭なで）は 1 秒そのままにならず出ない")
            freshHover(); hv(hp.body, 0); hover.noteStroke(now: t0 + 0.5); hv(hp.body, 1.0); hv(hp.body, 1.6)
            require(!hover.visible, "19 頭なでが成立した直後は出ない")
            hv(hp.body, 9.0); hv(hp.body, 10.0)
            require(hover.visible, "19 頭なでから 8 秒たてば、また出る")
            // 出さない状況（1 つずつ。どれも 1 秒そのままでも出ず、出ていれば消える）
            func blocked(_ name: String, on: () -> Void, off: () -> Void) {
                freshHover(); on(); hv(hp.body, 0); hv(hp.body, 1.2); hv(hp.body, 2.5)
                let ok1 = !hover.visible
                off(); hv(hp.body, 3.0); hv(hp.body, 4.1)
                let ok2 = hover.visible
                on(); hv(hp.body, 4.5)
                let ok3 = !hover.visible
                off(); hover.cancel()
                require(ok1 && ok2 && ok3, "19 出さない：\(name)（出ない→解けると出る→また出さない状況になると消える）")
            }
            blocked("画面共有中", on: { mo.sharing = true }, off: { mo.sharing = false })
            blocked("ほかの吹き出しが出ているとき", on: { bubble.say("確認です。", near: petFrame, hold: 30) }, off: { bubble.hide(); bubble.orderOut(nil) })
            blocked("設定オフ", on: { defaults.set(false, forKey: "hoverInfo") }, off: { defaults.removeObject(forKey: "hoverInfo") })
            blocked("飛んでいる最中", on: { animate("flight", duration: 60) { _ in } }, off: { cancelAnimation("flight") })
            blocked("隠れているあいだ", on: { hidePet(minutes: 0) }, off: { revealPet(); movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY)) })
            // 邪魔しないモード：確認用の口（quiet.setReasonForTest）で本物の QuietMode に「通話中」の理由を立てる。HoverBox.block が本物の quiet.holding を読んで止めること（touch-2）
            require(!self.quiet.holding && !hover.block(now: t0).quiet, "19 前提：邪魔しないモードは黙っていない")
            self.quiet.setReasonForTest("通話中")
            require(self.quiet.enabled && self.quiet.holding && hover.block(now: t0).quiet && hover.block(now: t0).any, "19 邪魔しないモードで黙っている間は、HoverBox.block が quiet を立てる")
            self.quiet.setReasonForTest(nil)
            blocked("邪魔しないモードで黙っているとき", on: { self.quiet.setReasonForTest("通話中") }, off: { self.quiet.setReasonForTest(nil) })
            // 押している間：PetView.mouseDown を呼んで本物の pressed を立てる（クリックなどの動きは起こさないよう、口を外してから）。ドラッグ中（dragging）は実際のマウスの移動が要るので動作では確かめない（block は同じ形の 1 行で、Block.any に効くことは test_touch で確認）
            let downEv = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            let upEv = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
            let keepClick = view.onClick, keepDouble = view.onDoubleClick, keepPress = view.onPress
            view.onClick = nil; view.onDoubleClick = nil; view.onPress = nil
            blocked("体を押している間", on: { view.mouseDown(with: downEv) }, off: { view.mouseUp(with: upEv) })
            view.mouseDown(with: downEv); require(view.pressed && hover.block(now: t0).pressed, "19 押している間は、HoverBox.block が pressed を立てる"); view.mouseUp(with: upEv)
            view.onClick = keepClick; view.onDoubleClick = keepDouble; view.onPress = keepPress
            require(!view.pressed && !self.quiet.holding, "19 後始末：押していない・黙っていない")
            // 次の予定（カレンダーがオンで許可済みのときだけ）
            freshHover(); hover.eventsProvider = { [MorningLogic.Event(title: "歯医者", start: Date().addingTimeInterval(3600)), MorningLogic.Event(title: "もう終わった予定", start: Date().addingTimeInterval(-600))] }
            let withNext = hover.composeText() ?? ""
            require(withNext.hasPrefix(expected + "\n次の予定 ") && withNext.hasSuffix(" 歯医者") && !withNext.contains("もう終わった"), "19 次の予定は 2 行目に（これから始まる最初の 1 件だけ）：\(withNext.replacingOccurrences(of: "\n", with: "⏎"))")
            hover.eventsProvider = { nil }
            require(hover.composeText() == expected, "19 カレンダーがオフ・未許可（nil）なら予定は足さない")
            // 記録が何も無いとき：何も出さない
            setStats(StatsDay(date: today))
            freshHover(); hv(hp.body, 0); hv(hp.body, 1.1)
            require(!hover.visible && hover.lastText == nil, "19 言うことが無いときは何も出さない")
            setStats(StatsDay(date: today, pomodoro: 0, task: 0, auto: 0, workSec: 4800, keys: 12345))
            defaults.set(false, forKey: "keyCount"); require(hover.composeText() == "作業 1 時間 20 分", "19 打鍵を数えない設定のときは打鍵を言わない"); defaults.removeObject(forKey: "keyCount")
            setStats(StatsDay(date: today, pomodoro: 2, task: 0, auto: 0, workSec: 4800, keys: 12345))
            // 本物の時計とタイマー：マウスが動かなくても 1 秒たてば出る（マウス位置だけ差し替える）
            hover.noteStroke(now: -1000)                            // 上で与えた作り物の時刻の「頭なで」を忘れる
            hover.cancel(); quiet(); wait(0.05)
            let tStart = Date()
            hover.mouseOverride = hp.body; hover.autoTick = true    // マウスが体の上に来た（数え始めは、この直後の最初の判定）
            hover.tick()
            require(!hover.visible, "19 本物の時計：乗った直後は出ない")
            require(waitUntil(2.0) { hover.visible }, "19 本物の時計：マウスが動かなくても、1 秒たつと自分のタイマーで出る（\(hover.block(now: CACurrentMediaTime())) mouse=\(String(describing: hover.mouseOverride)) body=\(hp.body) frame=\(petFrame) pressed=\(view.pressed) bubble=\(bubble.isVisible)）")
            let shownAfter = Date().timeIntervalSince(tStart)
            require(shownAfter >= 0.95 && shownAfter < 1.5, "19 本物の時計：乗ってから 1 秒前後で出た（\(String(format: "%.2f", shownAfter)) 秒）")
            // 画像：小さな吹き出し
            if let rep = hover.window.bubble.bitmapImageRepForCachingDisplay(in: hover.window.bubble.bounds) {
                hover.window.bubble.cacheDisplay(in: hover.window.bubble.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) { try? data.write(to: URL(fileURLWithPath: "build/live-touch-hover.png")); print("OK image build/live-touch-hover.png", data.count) }
            }
            hover.mouseOverride = nil; hover.autoTick = false; hover.cancel()

            // ================= 案 24 持ち上げるとぶらぶら・投げられる =================
            quiet(); movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY + 200)); _ = waitUntil(0.1) { false }
            require(defaults.object(forKey: "perch") == nil, "24 前提：窓に乗る設定（perch）は既定オフ＝床だけ")
            // 傾き（ドラッグ中）
            toss.begin(); require(hasFrameHooks, "24 ドラッグが始まると、傾きを進める登録ができる")
            var tb = CACurrentMediaTime()
            for i in 0..<40 {
                toss.track(CGPoint(x: 100 + CGFloat(i) * 30, y: 300), now: tb + Double(i) * 0.01)
                toss.frame(tb + Double(i) * 0.01 + 0.005)
            }
            let maxTilt = 12.0 * Double.pi / 180
            require(abs(toss.tilt - (-maxTilt)) < 0.02 && abs(scene.pet.zRotation - CGFloat(toss.tilt)) < 0.0001, "24 右へ 3000pt/s で動かすと、体が最大 12° まで傾く（\(String(format: "%.1f", toss.tilt * 180 / .pi))°）")
            tb += 1
            for i in 0..<40 { toss.track(CGPoint(x: 1300 - CGFloat(i) * 30, y: 300), now: tb + Double(i) * 0.01); toss.frame(tb + Double(i) * 0.01 + 0.005) }
            require(abs(toss.tilt - maxTilt) < 0.02, "24 左へ動かすと反対向きに傾く（\(String(format: "%.1f", toss.tilt * 180 / .pi))°）")
            toss.settleTilt()
            require(!hasFrameHooks, "24 放すと傾きを進める登録が外れる")
            require(waitUntil(1.0) { abs(scene.pet.zRotation) < 0.0001 && !isAnimating("toss-settle") }, "24 放すと傾きが 0 に戻る（\(scene.pet.zRotation)）")
            // 放して戻している最中にまたつかんだら、戻す動き（toss-settle）を止める（touch-7。zRotation を 2 か所が書いて震えないように）
            toss.begin(); tb += 1
            for i in 0..<40 { toss.track(CGPoint(x: 100 + CGFloat(i) * 30, y: 300), now: tb + Double(i) * 0.01); toss.frame(tb + Double(i) * 0.01 + 0.005) }
            toss.settleTilt()
            require(isAnimating("toss-settle"), "24 前提：放すと、傾きを戻す動き（toss-settle）が始まる")
            toss.begin()
            require(!isAnimating("toss-settle") && hasFrameHooks, "24 戻している最中にまたつかむと、戻す動きは止まる（傾きの登録だけが残る）")
            toss.settleTilt()
            require(waitUntil(1.0) { abs(scene.pet.zRotation) < 0.0001 && !isAnimating("toss-settle") && !hasFrameHooks }, "24 つかみ直して放すと、傾きは 0 に戻って登録も外れる")
            // 省エネ・動きを減らすときは傾けない
            model.set("petEco", true); toss.begin()
            require(!hasFrameHooks || !mo.eco, "24 省エネ中は傾きの登録をしない（省エネ：\(mo.eco)）")
            toss.settleTilt(); model.set("petEco", false)
            model.set("petStill", true); toss.begin()
            require(mo.reduced && !hasFrameHooks, "24 「じっとしている」のときは傾きの登録をしない")
            require(!toss.release(velocity: (3000, 0)), "24 「じっとしている」のときは勢いがあっても投げない（今まで通り）")
            toss.settleTilt(); model.set("petStill", false)
            require(!mo.reduced, "24 戻した")
            // 投げる：床から斜めに
            func flyAndWait(_ name: String, _ v: (vx: Double, vy: Double), from o: CGPoint) -> Bool {
                movePet(to: o); _ = waitUntil(0.05) { false }
                let thrown = toss.release(velocity: v)
                require(thrown && perch.inFlight && toss.tossing, "24 \(name)：飛び出した")
                require(waitUntil(5.0) { !perch.inFlight && !toss.tossing }, "24 \(name)：着地した（\(String(format: "%.2f", toss.lastPlan?.duration ?? 0)) 秒の飛行）")
                return thrown
            }
            let visBounds = CGRect(x: vis.minX - 0.5, y: vis.minY - 0.5, width: vis.width + 1, height: vis.height + 1)
            _ = flyAndWait("床から右斜め上へ 1200pt/s", (1200, 800), from: CGPoint(x: vis.midX - pw / 2 - 300, y: vis.minY))
            let landed = toss.lastEnd ?? .zero
            require(visBounds.contains(petFrame) && abs(petOrigin.y - vis.minY) < 0.5 && abs(landed.y - vis.minY) < 0.5 && !toss.lastPerched, "24 着地は画面の中で、窓が無いので床（y=\(Int(petOrigin.y)) / 床 \(Int(vis.minY))）")
            require(scene.airHeight == 0 && !perch.inFlight, "24 着地後は空中ではない・飛行の登録も終わっている")
            require(toss.lastPlan.map { abs($0.vx - 1200) < 1e-6 && !$0.bounced } == true, "24 その速さのまま飛んだ（跳ね返りなし）")
            // 右のふちで跳ね返る
            _ = flyAndWait("右のふち近くから右へ 2400pt/s", (2400, 500), from: CGPoint(x: vis.maxX - pw - 80, y: vis.minY))
            require(toss.lastPlan?.bounced == true && visBounds.contains(petFrame) && abs(petOrigin.y - vis.minY) < 0.5, "24 右のふちで 1 回跳ね返って、画面の中の床に着いた（x=\(Int(petOrigin.x)) / 右端 \(Int(vis.maxX - pw))）")
            require(petOrigin.x < vis.maxX - pw - 1 && toss.lastPlan.map { abs($0.vx2 + 1200) < 1e-6 } == true, "24 跳ね返ったあとの横の速さは半分で逆向き（-1200）で、ふちから戻った位置に着く")
            _ = flyAndWait("左のふち近くから左へ 2000pt/s", (-2000, 400), from: CGPoint(x: vis.minX + 70, y: vis.minY))
            require(toss.lastPlan?.bounced == true && visBounds.contains(petFrame), "24 左のふちでも跳ね返って画面の中に着いた（x=\(Int(petOrigin.x))）")
            // 別の画面へは飛ばさない（飛んでいる間もずっと今の画面の可視範囲の中）
            movePet(to: CGPoint(x: vis.maxX - pw - 20, y: vis.minY)); _ = waitUntil(0.05) { false }
            var worst = 0.0
            require(toss.release(velocity: (2600, 900)) && perch.inFlight, "24 投げ出された（これが無いと、飛ばなかったときも「はみ出し 0」で通ってしまう。touch-10）")
            var flightSamples = 0
            let endFlight = Date().addingTimeInterval(5)
            while perch.inFlight && Date() < endFlight {
                worst = max(worst, Double(max(petFrame.maxX - vis.maxX, vis.minX - petFrame.minX, vis.minY - petFrame.minY, petFrame.maxY - vis.maxY)))
                flightSamples += 1
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            require(flightSamples > 3 && !perch.inFlight, "24 飛んでいる間を測れた（\(flightSamples) 回測って、着地した）")
            require(worst <= 0.5, "24 飛んでいる間も、今の画面の可視範囲の外へ出ない（はみ出し最大 \(String(format: "%.1f", worst)) pt）")
            // 弱いと投げない・設定オフ
            movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY)); let still0 = petOrigin
            require(!toss.release(velocity: (400, 300)) && !perch.inFlight, "24 700pt/s 未満は投げない（今まで通り）")
            model.set("petToss", false)
            require(!toss.release(velocity: (3000, 0)) && !perch.inFlight, "24 設定オフ（petToss）では投げない")
            toss.begin(); require(!hasFrameHooks, "24 設定オフでは傾きも出さない"); toss.settleTilt()
            model.set("petToss", true)
            require(petOrigin == still0, "24 投げなかったときは位置が動かない")
            // 窓に乗る（窓の一覧を差し替えた確認。乗る判定は Perch.afterDrop と同じ規則）
            perch.enabled = true
            let winTop = vis.minY + 260, winSpan = (vis.midX - 260)...(vis.midX + 260)
            perch.windowsProvider = { [PerchWindow(id: 4242, frame: CGRect(x: vis.midX - 300, y: winTop - 400, width: 600, height: 400), span: winSpan)] }
            movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY)); _ = waitUntil(0.05) { false }
            require(toss.release(velocity: (0, 1500)), "24 窓の真下から真上へ 1500pt/s で投げる")
            require(waitUntil(5.0) { !perch.inFlight }, "24 着地した")
            require(toss.lastPlan?.landedOn == 0 && abs((toss.lastEnd?.y ?? 0) - winTop) < 0.5, "24 窓の上辺に着地した（y=\(Int(toss.lastEnd?.y ?? 0)) / 窓の上辺 \(Int(winTop))）")
            require(toss.lastPerched, "24 窓に乗った扱いになった（Perch.afterDrop と同じ規則）")
            perch.cancelFlight(); perch.enabled = false; perch.windowsProvider = nil
            // 放したときの配線（onDragStart / onDragEnd から touchDragStart / touchDragEnd）
            movePet(to: CGPoint(x: vis.midX - pw / 2 - 200, y: vis.minY)); quiet(); _ = waitUntil(0.05) { false }
            view.onDragStart?()
            require(hasFrameHooks, "24 onDragStart で傾きの登録ができる")
            var o = petOrigin
            for _ in 0..<10 { o.x += 150; toss.track(o, now: CACurrentMediaTime()); Thread.sleep(forTimeInterval: 0.01) }   // 本物の時計で約 4000pt/s 以上（上限 2600 に収まる）
            fx.clear(); faces.cancel()      // fx（案 30）：つかんだときのびっくり（飾りの frame hook）は 1 秒ほど続く。ここは傾きの登録（toss-tilt）が外れることだけを見たいので片づける
            print("INFO 放す前の速さ", toss.velocity())
            view.onDragEnd?()
            require(perch.inFlight && toss.tossing && !hasFrameHooks, "24 onDragEnd で、勢いがあれば投げる（飛んでいる・傾きの登録は外れる）")
            require(waitUntil(5.0) { !perch.inFlight } && visBounds.contains(petFrame), "24 実際の onDragEnd の経路でも画面の中に着く")
            quiet()
            view.onDragStart?(); view.onDragEnd?()
            require(!perch.inFlight && !toss.tossing && visBounds.contains(petFrame), "24 動かさずに放すと今まで通り（投げない）")
            quiet()

            // ================= 案 23 画面のはしでひょっこり =================
            movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY)); quiet()
            let others = NSScreen.screens.filter { $0 != scr }.map { $0.frame }
            let sfr = scr.frame
            let probe = CGRect(x: sfr.minX, y: vis.minY, width: pw, height: ph)
            let edgeList: [PeekPure.Edge] = [.left, .right].filter { PeekPure.isOuter($0, screen: sfr, visible: vis, others: others, pet: probe) }
            print("INFO 画面 \(NSScreen.screens.count) 枚・外側のはし：\(edgeList.map { $0.rawValue }.joined(separator: "・"))（Dock が左右にあるか、隣の画面がある側は使えない）")
            require(peek.waiting == false && defaults.object(forKey: "petPeek") == nil && !peek.enabled, "23 前提：待っていない・設定は既定のまま（オフ）")
            movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY))
            require(!peek.drop() && !peek.waiting, "23 画面の真ん中で放しても待たない")
            // 既定（オフ）のままでは、はしまで運んでも待たない（touch-5。コードが読む既定を `?? true` に戻すと落ちる）
            if let e0 = edgeList.first {
                movePet(to: CGPoint(x: e0 == .left ? sfr.minX - 30 : sfr.maxX - pw + 30, y: vis.minY)); _ = waitUntil(0.05) { false }
                require(!peek.drop() && !peek.waiting && !isAnimating("peek"), "23 既定（オフ）のままでは、はしまで運んで放しても待たない・動かさない")
                clampToScreen(); quiet()
            }
            model.set("petPeek", true)                              // ここから先は、オンにして確かめる（確認用アプリだけの別の保存先。起動引数 -petPeek だと設定画面から切れず、オフの確認ができないので、この中でオンにする）
            require(peek.enabled && defaults.bool(forKey: "petPeek"), "23 オンにした（以降の確認はオンで）")
            for e in edgeList {                                    // 使える側（左・右）それぞれで同じ確認をする
                movePet(to: CGPoint(x: vis.midX - pw / 2, y: vis.minY)); quiet()
                let hiddenX = CGFloat(PeekPure.originX(e, width: Double(pw), screen: sfr, out: false))
                let outX = CGFloat(PeekPure.originX(e, width: Double(pw), screen: sfr, out: true))
                let visX = CGFloat(PeekPure.visibleX(e, width: Double(pw), screen: sfr))
                let startX = e == .left ? sfr.minX - 30 : sfr.maxX - pw + 30
                func atEdge() { movePet(to: CGPoint(x: startX, y: vis.minY)); _ = waitUntil(0.05) { false } }
                func hiddenFrame() -> CGRect { CGRect(x: hiddenX, y: petOrigin.y, width: pw, height: ph) }
                func mouseAt(_ d: CGFloat) -> CGPoint { e == .left ? CGPoint(x: hiddenFrame().maxX + d, y: petFrame.midY) : CGPoint(x: hiddenFrame().minX - d, y: petFrame.midY) }
                atEdge()
                require(peek.drop() && peek.waiting, "23 外側の\(e == .left ? "左" : "右")のはしまで運んで放すと、待ちに入る")
                require(waitUntil(1.0) { !isAnimating("peek") } && abs(petOrigin.x - hiddenX) < 1, "23 体の約半分が画面の外に出た位置で待つ（x=\(Int(petOrigin.x)) / 待ち位置 \(Int(hiddenX))）")
                let petF = petFrame, shownW = e == .left ? petF.maxX - sfr.minX : sfr.maxX - petF.minX
                require(shownW > pw * 0.5 && shownW < pw * 0.6 && !sfr.insetBy(dx: -1, dy: -1).contains(petF), "23 画面の中に見えているのは体の約 55%（\(Int(shownW)) / \(Int(pw)) pt）で、体の枠は画面の外へはみ出している")
                require(sfr.contains(CGPoint(x: petF.midX, y: petF.midY)), "23 体の中心はまだ画面の中（petScreen が変わらない）")
                clampToScreen()
                require(abs(petOrigin.x - hiddenX) < 1.01, "23 clampToScreen は待っているあいだ、その位置を内側へ戻さない")
                stroll(force: true); require(!strolling, "23 待っているあいだは散歩しない")
                peek.tick(mouse: mouseAt(600)); require(!peek.out, "23 マウスが遠いあいだは出てこない")
                peek.tick(mouse: mouseAt(140)); require(peek.out, "23 マウスが 150pt 以内に近づくと、顔を出す")
                require(waitUntil(1.0) { !isAnimating("peek") } && abs(petOrigin.x - outX) < 1, "23 顔を出す位置まで出てきた（x=\(Int(petOrigin.x)) / 顔を出す位置 \(Int(outX))）")
                peek.tick(mouse: mouseAt(170)); require(peek.out, "23 150〜190pt のあいだは出たまま（出入りでばたつかない）")
                peek.tick(mouse: mouseAt(260)); require(!peek.out, "23 190pt より離れると戻る")
                require(waitUntil(1.0) { !isAnimating("peek") } && abs(petOrigin.x - hiddenX) < 1, "23 待ち位置へ戻った")
                // 隣に画面がある側では使わない（純粋部分でも確認済み。ここでは、実際の画面の並びで判定）
                require(PeekPure.isOuter(e, screen: sfr, visible: vis, others: others, pet: petFrame), "23 この側は外側のはし（隣の画面なし・Dock なし）")
                // クリックで画面の中へ戻る
                view.onClick?()
                require(waitUntil(1.0) { !isAnimating("peek") } && abs(petOrigin.x - visX) < 1 && !peek.waiting, "23 クリックで画面の中へ戻る（待ちをやめる。x=\(Int(petOrigin.x))）")
                bubble.hide(); bubble.orderOut(nil)
                // つかむと待ちをやめる
                atEdge(); require(peek.drop(), "23 もう一度待ちに入る"); _ = waitUntil(1.0) { !isAnimating("peek") }
                view.onDragStart?(); require(!peek.waiting, "23 つかむと待ちをやめる（ドラッグで元に戻せる）")
                view.onDragEnd?(); _ = waitUntil(1.0) { !isAnimating("peek") }
                quiet()
                // 設定オフ：待たない・内側へ戻す
                atEdge(); require(peek.drop(), "23 （設定オフの前に）待ちに入る"); _ = waitUntil(1.0) { !isAnimating("peek") }
                defaults.set(false, forKey: "petPeek")              // 設定画面（model.set）を通さない：ほかの反映が clampToScreen を呼ぶと、下の確認の意味が無くなる
                require(!visBounds.contains(petFrame), "23 前提：設定を切った直後は、まだ半分外にいる")
                require(!peek.waiting && visBounds.contains(petFrame), "23 設定オフにすると待ちをやめて、clampToScreen を呼ばなくても画面の中へ戻る（touch-6）")
                model.set("petPeek", false)
                clampToScreen(); require(visBounds.contains(petFrame), "23 設定オフでは clampToScreen が内側へ戻す")
                atEdge(); require(!peek.drop(), "23 設定オフでは、はしまで運んでも待たない")
                model.set("petPeek", true); clampToScreen()
                // 待ち位置〜顔を出す位置のあいだから外れたら（Dock を動かす・隣の画面ができるなどでも同じ道）、半分外のまま残さず画面の中へ戻る（touch-6）
                atEdge(); require(peek.drop(), "23 （待ちが外れる確認の前に）待ちに入る"); _ = waitUntil(1.0) { !isAnimating("peek") }
                movePet(to: CGPoint(x: e == .left ? outX + 5.5 : outX - 5.5, y: vis.minY))
                require(!visBounds.contains(petFrame), "23 前提：待ち位置〜顔を出す位置の外へ少し動かした。体の一部はまだ画面の外")
                require(!peek.waiting && visBounds.contains(petFrame), "23 位置が待ちの範囲から外れたら、clampToScreen を呼ばなくても画面の中へ戻る（touch-6）")
                // はしから 10pt 内側で放しても（24pt 以内）待ちに入る。待ち位置へ動いている最中は、動き始めの位置が範囲の外でも待ちを外さない
                movePet(to: CGPoint(x: e == .left ? sfr.minX + 10 : sfr.maxX - pw - 10, y: vis.minY)); _ = waitUntil(0.05) { false }
                require(peek.drop() && isAnimating("peek"), "23 はしから 10pt 内側で放しても待ちに入る（動き始め）")
                peek.tick(mouse: mouseAt(600))
                require(peek.waiting, "23 待ち位置へ動いている最中に判定が来ても、待ちは外れない")
                require(waitUntil(1.0) { !isAnimating("peek") } && peek.waiting && abs(petOrigin.x - hiddenX) < 1, "23 そのまま待ち位置に着く（x=\(Int(petOrigin.x)) / 待ち位置 \(Int(hiddenX))）")
                clampToScreen(); quiet()
                // 歩き・呼ばれたときは待ちをやめる
                atEdge(); require(peek.drop(), "23 待ちに入る"); _ = waitUntil(1.0) { !isAnimating("peek") }
                _ = summonPet(mouse: CGPoint(x: vis.midX, y: vis.midY)); require(!peek.waiting, "23 呼ばれる（ここへおいで）と待ちをやめて歩き出す")
                stopStroll(); clampToScreen(); quiet()
                // 隣の画面があるとき：その側のはしは使えない（実際の並びで、隣の画面を足した判定）
                require(PeekPure.dropEdge(frame: CGRect(x: startX, y: vis.minY, width: pw, height: ph), screen: sfr, visible: vis, others: others + [e == .left ? CGRect(x: sfr.minX - 1000, y: sfr.minY, width: 1000, height: sfr.height) : CGRect(x: sfr.maxX, y: sfr.minY, width: 1000, height: sfr.height)]) == nil, "23 同じ側に隣の画面があるなら、はしまで運んでも待たない")
                // 「じっとしている」のときは動かさずに、その位置へ移す
                model.set("petStill", true); atEdge()
                require(peek.drop() && !isAnimating("peek") && abs(petOrigin.x - hiddenX) < 1.01, "23 「じっとしている」のときは、動かさずに待ち位置へ移る（tween なし）")
                peek.tick(mouse: mouseAt(100)); require(peek.out && !isAnimating("peek") && abs(petOrigin.x - outX) < 1.01, "23 「じっとしている」のときは、顔を出すのも動かさずに移す（out=\(peek.out) 動き中=\(isAnimating("peek")) x=\(petOrigin.x) 目標=\(outX) 待ち=\(peek.waiting) マウス=\(mouseAt(100)) 枠=\(petFrame)）")
                model.set("petStill", false); peek.leave(); clampToScreen(); quiet()
                // なめらか表示（実験）：窓は画面全体のまま、体の位置だけが外へ出る
                let o0 = petOrigin; overlay = true; applyStage(origin: o0); movePet(to: CGPoint(x: o0.x, y: vis.minY)); quiet()
                require(panel.frame == sfr && overlay, "23 なめらか表示：窓は画面全体")
                atEdge()
                require(peek.drop(), "23 なめらか表示でも、はしまで運ぶと待ちに入る"); _ = waitUntil(1.0) { !isAnimating("peek") }
                require(abs(petOrigin.x - hiddenX) < 1 && panel.frame == sfr, "23 なめらか表示：待ち位置（x=\(Int(petOrigin.x))）で、窓は動かない")
                let nodeX = scene.pet.position.x, expectX = petOrigin.x - panel.frame.minX + pw / 2
                require(abs(nodeX - expectX) < 1, "23 なめらか表示：キャラの絵の位置が窓の中で外へはみ出した位置になる（絵の x=\(Int(nodeX))）")
                var vp: CGPoint?
                for iy in stride(from: 4, to: Int(petHeight), by: 6) { for ix in stride(from: 4, to: Int(petHeight * 192 / 208), by: 6) {
                    let k = petSize.height / petHeight
                    let lp = CGPoint(x: CGFloat(ix), y: CGFloat(iy)), p = CGPoint(x: petFrame.minX + lp.x * k, y: petFrame.minY + lp.y * k)
                    if vp == nil, scene.hits(lp), sfr.contains(p) { vp = p }
                } }
                if let vp { panel.ignoresMouseEvents = true; hitTest(at: vp); require(!panel.ignoresMouseEvents, "23 なめらか表示：見えている体の上でクリック判定が効く") } else { print("INFO 見えている体の点が見つからなかった") }
                clampToScreen(); require(abs(petOrigin.x - hiddenX) < 1.01, "23 なめらか表示でも clampToScreen は待ち位置を戻さない")
                peek.tick(mouse: mouseAt(100)); _ = waitUntil(1.0) { !isAnimating("peek") }
                require(peek.out && abs(petOrigin.x - outX) < 1, "23 なめらか表示でも、近づくと顔を出す")
                peek.leave(); let o1 = petOrigin; overlay = false; applyStage(origin: o1); clampToScreen(); quiet()
                require(panel.frame.size == petSize && visBounds.contains(petFrame), "23 なめらか表示を戻すと、窓は体の大きさに戻り、体は画面の中に収まる")
            }
            if edgeList.isEmpty { print("SKIP 23 この画面の並びでは、外側のはし（隣の画面も Dock も無い左右）が無いので、実際の画面での待ちは確かめられない（純粋部分の試験で確認）") }

            // ================= 設定の画像（動き・おしゃべりのページ）=================
            for k in ["petToss", "petPeek", "hoverInfo"] { defaults.removeObject(forKey: k) }          // 既定に戻してから画像を撮り、設定画面の読み方でも確かめる（ひょっこりだけオフの見た目になる）
            model.page = .motion
            let host = NSHostingView(rootView: StudioView(m: model))
            host.frame = NSRect(x: 0, y: 0, width: 780, height: 1000)
            let sw = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            sw.contentView = host
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]), data.count > 10000 { try? data.write(to: URL(fileURLWithPath: "build/live-touch-motion.png")); print("OK image build/live-touch-motion.png", data.count) } else { print("FAIL image motion"); exit(3) }
            }
            for (k, want) in [("petToss", true), ("petPeek", false), ("hoverInfo", true)] { require(model.bool(k) == want, "設定 \(k) は画面から読むと既定どおり（\(want ? "オン" : "オフ")）") }
            model.set("petEco", true)
            print("INFO 確認用アプリの動作時間", String(format: "%.1f", Date().timeIntervalSince(tStartAll)), "秒（取り決めは 1 回 20 秒以内）")
