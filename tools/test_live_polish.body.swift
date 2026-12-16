            setvbuf(stdout, nil, _IOLBF, 0)                                   // 1 行ずつ出す（途中で落ちても、どこまで進んだか残る）
            let started = Date()
            // 窓がほかの窓に隠れていると App Nap で眠ってタイマーが遅れる。確認のあいだだけ眠らせない
            let napGuard = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "deskpet polish live check")
            Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in _ = napGuard }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded（\(scene.sheet.cols) 列 × \(scene.sheet.rows) 行）")
            require(DeskpetPaths.support.path.contains("deskpet-check"), "support dir is the temp dir")
            idleTimer?.invalidate(); chatTimer?.invalidate(); stopStroll()      // 勝手に歩き出したり話したりしない（確認を乱さない）
            quiet.zoomRunning = { false }
            func state() -> String { "holding=\(quiet.holding) reason=\(quiet.reason ?? "-") pending=\(quiet.pendingCount) bubble=\(bubble.showing)" }

            // ===== S1 休憩の声かけ（案 14）：邪魔しないモード中は預かり、終わったあとに 1 回だけ出す =====
            step(1.0) { [self] in bubble.hide() }                                   // 起動のあいさつの吹き出しを消す
            step(0.3) { [self] in
                require(breakMinutes == 60 && !eyeBreakOn && !breakMutedToday, "S1: 既定は 60 分・目の休憩オフ・今日は言わない、ではない")
                require(!quiet.holding && quiet.pendingCount == 0 && !bubble.showing, "S1: はじめは邪魔しないモードではなく、預かりも吹き出しも無い")
                quiet.call.forced = true; quiet.refreshNow()                         // 通話中を外から与える（本物の判定の道で）
            }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                require(ok && quiet.reason == "通話中", "S1: 邪魔しないモード（通話中）になった（\(state())）")
                let unread0 = inbox.unread
                companion.breakCheck(idle: 0, elapsedMin: 60)
                require(quiet.pendingCount == 1 && !bubble.showing, "S1: 60 分の節目が来ても吹き出しは出さず、1 件預かる（\(state())）")
                companion.breakCheck(idle: 0, elapsedMin: 120)
                require(quiet.pendingCount == 1 && !bubble.showing, "S1: 預かっている間に次の節目（120 分）が来ても重ねない（\(state())）")
                require(inbox.unread == unread0 + 1, "S1: 預かった知らせは通知履歴に 1 件だけ残る（未読 \(unread0) → \(inbox.unread)）")
                quiet.call.forced = false; quiet.refreshNow()                        // 終わる
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 && bubble.showing }) { [self] ok in
                require(ok, "S1: 邪魔しないモードが終わると、預かった分が出る（\(state())）")
                let t = bubble.bubble.full
                require(!t.isEmpty && !t.hasPrefix("お知らせが"), "S1: 2 回分たまっても 1 回だけ（まとめの文ではない）：\(t)")
                bubble.hide()
            }
            step(0.4) { [self] in
                companion.breakCheck(idle: 0, elapsedMin: 180)                        // 終わったあとの次の節目は、今すぐ出る
                require(bubble.showing && quiet.pendingCount == 0, "S1: 終わったあとの次の節目（180 分）は今すぐ出る（\(state())）")
                bubble.hide()
                // 今日はもう休憩を言わない：邪魔しないモード中でも預からない
                defaults.set(BreakLogic.dayKey(Date()), forKey: App.breakMutedKey)
                require(breakMutedToday, "S1: 今日はもう言わない（印）")
                quiet.call.forced = true; quiet.refreshNow()
            }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                require(ok, "S1: もう一度、邪魔しないモードになった（\(state())）")
                companion.breakCheck(idle: 0, elapsedMin: 240)
                require(quiet.pendingCount == 0 && !bubble.showing, "S1: 今日はもう言わない、のときは預からない（\(state())）")
                defaults.removeObject(forKey: App.breakMutedKey)
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(4, { [self] in !quiet.holding }) { [self] ok in
                require(ok && quiet.pendingCount == 0, "S1: 終わっても何も出ない（\(state())）")
                // 隠れている間（hidePet）も、捨てずに預かって、出てきたときに出す
                hidePet(minutes: 5)
                require(mo.concealed, "S1: 隠れた")
                companion.breakCheck(idle: 0, elapsedMin: 300)
                require(!bubble.showing, "S1: 隠れている間は吹き出しを出さない")
                revealPet()
            }
            stepWait(4, { [self] in bubble.showing }) { [self] ok in
                require(ok, "S1: 隠れていたあと出てきたら、預かった休憩の声かけが出る（\(state())）")
                bubble.hide()
            }

            step(0.2) { [self] in
                print("OK live polish（\(String(format: "%.1f", Date().timeIntervalSince(started))) 秒）")
                exit(0)
            }
