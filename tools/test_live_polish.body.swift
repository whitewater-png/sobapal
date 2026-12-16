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

            step(1.0) { [self] in bubble.hide() }                                   // 起動のあいさつの吹き出しを消す

            // ===== S3 吹き出しが出ている間は、記念日を次の tick に回す（朝のひとことを上書きして消さない） =====
            step(0.2) { [self] in
                var e = BondStore.load(defaults); e.first = BondLogic.dayKey(Calendar.current.date(byAdding: .day, value: -6, to: Date())!); BondStore.save(e, defaults)    // 7 日目
                speak("朝のひとこと（試験）", hold: 14)
                require(bubble.showing && bubble.bubble.full == "朝のひとこと（試験）", "S3: （前提）朝のひとこと相当の吹き出しが出ている")
                require(!bond.celebrateWhenFree(), "S3: 吹き出しが出ている間は、記念日を言わない（次の tick へ）")
                require(!BondStore.load(defaults).said.contains("d7") && bubble.bubble.full == "朝のひとこと（試験）", "S3: 言った印は付けず、吹き出しも上書きしない")
                bubble.hide()
                require(bond.celebrateWhenFree() && BondStore.load(defaults).said.contains("d7"), "S3: 吹き出しが消えたあとの次の tick で、その日のうちに言う")
                bubble.hide()
            }

            // ===== F5 段階アップの待ち上限と二重予約 =====
            var u0 = 0, g0 = 0
            step(0.3) { [self] in
                bond.levelUpMaxWait = 3
                speak("出しっぱなしの吹き出し（試験）", hold: 30, lock: true)                    // 上書き禁止の吹き出し＝消えるまで待っていたら永久に言えない
                require(bubble.locked, "F5: （前提）上書き禁止の吹き出しが 30 秒出ている")
                u0 = inbox.unread
                bond.levelUp()
            }
            step(1.5) { [self] in require(inbox.unread == u0, "F5: 上限（3 秒）の前はまだ言わない（待っている）") }
            stepWait(6, { [self] in inbox.unread > u0 }) { [self] ok in
                require(ok && inbox.unread == u0 + 1, "F5: 吹き出しが出しっぱなしでも、待ちの上限（3 秒）で言う（受信箱に残る。吹き出しは上書き禁止のまま）")
                bubble.hide(); bond.levelUpMaxWait = 40
                g0 = bubble.generation                                                           // 吹き出しを出した回数（同じ文は受信箱でまとまるので、出した回数で数える）
                bond.levelUp(); bond.levelUp(); bond.levelUp()                                   // 待っている間に何度来ても、予約は 1 つ
            }
            step(1.4) { [self] in                                                                // 1 回目の文（1 秒後）が出たら消す。予約が 2 つ以上あると、次の見直し（2 秒後）に消えた吹き出しを見て、もう一度言う
                require(bubble.generation - g0 == 1 && bubble.bubble.full == "もっとなかよくなれた気がします。", "F5: 段階アップの文が 1 回出る（吹き出しを出した回数 \(bubble.generation - g0)）")
                bubble.hide()
            }
            step(2.2) { [self] in
                require(bubble.generation - g0 == 1, "F5: 3 回続けて段階アップが来ても、言うのは 1 回だけ（予約は 1 つ。吹き出しを出した回数 \(bubble.generation - g0)）")
                bubble.hide()
            }

            // ===== S1 休憩の声かけ（案 14）：邪魔しないモード中は預かり、終わったあとに 1 回だけ出す =====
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

            // ===== P1・P3・P4 預かったあとに事情が変わったら、出す直前に捨てる（査読者の LEAK の場面と同じ） =====
            func fresh() { companion.workRestarted(at: Date()) }                    // 連続作業を数え直す（節目の記録も戻る）
            // P1 休憩：邪魔しないモード中に預かる → 「今日はもう休憩を言わない」→ 終わっても出ない（言いません、の返事だけ）
            step(0.3) { [self] in quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                require(ok, "P1: 邪魔しないモード（\(state())）")
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                require(quiet.pendingCount == 1, "P1: （前提）休憩が 1 件預かられた（\(state())）")
                toggleBreakMute()                                                    // メニュー「今日はもう休憩を言わない」
                require(breakMutedToday, "P1: 今日はもう言わない（印）")
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 && bubble.showing }) { [self] ok in
                let t = bubble.bubble.full
                require(ok, "P1: 終わったあとに「言いません」の返事は出る（\(state())）")
                require(!t.hasPrefix("お知らせが") && t.contains("言いません"), "P1 LEAK: 今日はもう休憩を言わない を選んだのに、預かった休憩の声かけが出た：\(t)")
                bubble.hide(); defaults.removeObject(forKey: App.breakMutedKey)
            }
            // P1 目の休憩：預かったあとに目の休憩を切る → 終わっても出ない
            step(0.3) { [self] in defaults.set(true, forKey: "eyeBreak"); quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 20)
                require(ok && quiet.pendingCount == 1, "P1 目: （前提）目の休憩が 1 件預かられた（\(state())）")
                defaults.set(false, forKey: "eyeBreak")
                require(quiet.pendingCount == 0, "P1 目: 目の休憩を切ったら、預かった分は数えない（頭の上の「！」も消える。\(state())）")
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(4, { [self] in !quiet.holding }) { _ in }
            step(2.2) { [self] in require(!bubble.showing, "P1 目 LEAK: 目の休憩を切ったのに、預かった分が出た：\(bubble.bubble.full)") }
            // P3 日またぎ：預けたあとに日が変わったら捨てる。同じ日の新しい節目は、また預けられる（同じ文でも消されない）
            step(0.3) { [self] in quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                require(ok && quiet.pendingCount == 1, "P3: （前提）休憩が 1 件預かられた（\(state())）")
                companion.nowProvider = { Date().addingTimeInterval(86_400) }        // 日が変わった
                require(quiet.pendingCount == 0, "P3: 日が変わったら、預かった分は古い（\(state())）")
                companion.breakCheck(idle: 0, elapsedMin: 120)
                require(quiet.pendingCount == 1, "P3: 次の日の新しい節目は、また預かる（\(state())）")
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 && bubble.showing }) { [self] ok in
                require(ok && !bubble.bubble.full.hasPrefix("お知らせが"), "P3: 終わったあとは、新しい日の分だけが 1 回出る（古い分は出ない）：\(bubble.bubble.full)")
                bubble.hide(); companion.nowProvider = { Date() }
            }
            // P3 席を離れた：連続作業が数え直されたら捨てる
            step(0.3) { [self] in quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                require(ok && quiet.pendingCount == 1, "P3 席: （前提）休憩が 1 件預かられた（\(state())）")
                companion.workRestarted(at: Date())                                  // 10 分以上の離席で数え直された（tick の idle > 600 と同じ道）
                require(quiet.pendingCount == 0, "P3 席: 席を離れて数え直されたら、預かった分は古い（\(state())）")
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(4, { [self] in !quiet.holding }) { _ in }
            step(2.2) { [self] in require(!bubble.showing, "P3 席 LEAK: 席を離れたあとなのに、預かった休憩が出た：\(bubble.bubble.full)") }
            // P4 隠れている間：節目が 2 回来ても 1 回だけ（held の `|| app.mo.concealed` を外すと 2 件預かって、まとめの文になる）
            step(0.3) { [self] in
                hidePet(minutes: 5)
                require(mo.concealed, "P4: 隠れた")
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60); companion.breakCheck(idle: 0, elapsedMin: 120)
                require(!bubble.showing, "P4: 隠れている間は吹き出しを出さない")
                revealPet()
            }
            stepWait(4, { [self] in bubble.showing }) { [self] ok in
                require(ok && !bubble.bubble.full.hasPrefix("お知らせが"), "P4: 隠れている間に 2 回節目が来ても、出てきたときは 1 回だけ（まとめの文ではない）：\(bubble.bubble.full)")
                bubble.hide()
            }
            // P1 隠れている間：預かったあとに「今日はもう休憩を言わない」→ 出てきても出ない
            step(0.3) { [self] in
                hidePet(minutes: 5)
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                toggleBreakMute()
                revealPet()
            }
            stepWait(4, { [self] in bubble.showing }) { [self] ok in
                let t = bubble.bubble.full
                require(ok && !t.hasPrefix("お知らせが") && t.contains("言いません"), "P1 隠れ LEAK: 隠れている間に預かった休憩が、「今日はもう言わない」のあとに出た：\(t)")
                bubble.hide(); defaults.removeObject(forKey: App.breakMutedKey)
            }
            // P3 隠れている間に日が変わった：出てきても出ない（預かりに新しい知らせが入らなくても、出す直前に確かめ直す）
            step(0.3) { [self] in
                hidePet(minutes: 5)
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                companion.nowProvider = { Date().addingTimeInterval(86_400) }
                revealPet()
            }
            step(2.5) { [self] in
                require(!bubble.showing, "P3 隠れ LEAK: 隠れている間に日が変わったのに、預かった休憩が出た：\(bubble.bubble.full)")
                companion.nowProvider = { Date() }
            }

            // ===== L1 別の道へ引き継ぐときも、出す直前に確かめ直す（Quiet → Motion、Motion → Quiet） =====
            // L1-a（Quiet 1 件 → 隠れている間の預かり）：通話中に休憩を預かる → 終わる前に隠れる → 通話が終わる → 今日はもう言わない → 出てくる
            step(0.3) { [self] in quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                require(ok && quiet.pendingCount == 1, "L1-a: （前提）休憩が 1 件預かられた（\(state())）")
                hidePet(minutes: 5)
                require(mo.concealed, "L1-a: 隠れた")
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 }) { [self] ok in
                require(ok && mo.concealed && !bubble.showing, "L1-a: 通話が終わると、預かりは隠れている間の預かりへ回る（\(state())）")
                toggleBreakMute()                                                    // 今日はもう休憩を言わない
                revealPet()
            }
            stepWait(4, { [self] in bubble.showing }) { [self] ok in
                let t = bubble.bubble.full
                require(ok && !t.hasPrefix("お知らせが") && t.contains("言いません"), "L1-a LEAK: 別の道へ回った休憩が、「今日はもう言わない」のあとに出た：\(t)")
                bubble.hide(); defaults.removeObject(forKey: App.breakMutedKey)
            }
            // L1-b（Quiet 2 件のまとめ → 隠れている間の預かり）：休憩と目の休憩の 2 件
            step(0.3) { [self] in defaults.set(true, forKey: "eyeBreak"); quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 20); companion.breakCheck(idle: 0, elapsedMin: 60)
                require(ok && quiet.pendingCount == 2, "L1-b: （前提）目の休憩と休憩が 2 件預かられた（\(state())）")
                hidePet(minutes: 5)
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 }) { [self] ok in
                require(ok && mo.concealed && !bubble.showing, "L1-b: 通話が終わると、2 件のまとめが隠れている間の預かりへ回る（\(state())）")
                toggleBreakMute()
                revealPet()
            }
            stepWait(4, { [self] in bubble.showing }) { [self] ok in
                let t = bubble.bubble.full
                require(ok && !t.hasPrefix("お知らせが") && t.contains("言いません"), "L1-b LEAK: 2 件のまとめが、「今日はもう言わない」のあとに出た：\(t)")
                bubble.hide(); defaults.removeObject(forKey: App.breakMutedKey); defaults.set(false, forKey: "eyeBreak")
            }
            // L1-c（隠れている間 → 出てきたとき通話中でまた Quiet へ）
            step(0.3) { [self] in hidePet(minutes: 5); quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                require(ok && mo.concealed, "L1-c: （前提）隠れていて、通話中")
                revealPet()                                                          // 隠れている間の預かりが出る → 通話中なので、邪魔しない預かりへ
                require(quiet.pendingCount == 1 && !bubble.showing, "L1-c: 出てきても通話中なので、また預かる（\(state())）")
                toggleBreakMute()
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 && bubble.showing }) { [self] ok in
                let t = bubble.bubble.full
                require(ok && !t.hasPrefix("お知らせが") && t.contains("言いません"), "L1-c LEAK: 出てきたあとにまた預かった休憩が、「今日はもう言わない」のあとに出た：\(t)")
                bubble.hide(); defaults.removeObject(forKey: App.breakMutedKey)
            }

            // ===== L2 一時的に無効（ミュート中など）の分を、別の知らせが来ても外さない（解除すれば出る） =====
            // L2-a（邪魔しないモード中）
            step(0.3) { [self] in quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                require(ok && quiet.pendingCount == 1, "L2-a: （前提）休憩が 1 件預かられた（\(state())）")
                toggleBreakMute()                                                    // ミュート：休憩は一時的に無効（返事が 1 件）
                speak("別の知らせ（試験）", hold: 5)                                    // 別の知らせが来る（預かりの先頭で古い分を整理する場所）
                toggleBreakMute()                                                    // 解除：休憩はまた有効（返事がもう 1 件）
                require(!breakMutedToday && quiet.pendingCount == 4, "L2-a: 解除すると、休憩・返事・別の知らせ・返事の 4 件（\(state())）")
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 && bubble.showing }) { [self] ok in
                require(ok && bubble.bubble.full.hasPrefix("お知らせが 4 件"), "L2-a: 終わったあと、休憩も含めて 4 件が出る（取りこぼさない）：\(bubble.bubble.full)")
                bubble.hide()
            }
            // L2-b（隠れている間）
            step(0.3) { [self] in
                hidePet(minutes: 5)
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 60)
                toggleBreakMute()
                speak("別の知らせ（試験）", hold: 5)
                toggleBreakMute()
                revealPet()
            }
            stepWait(4, { [self] in bubble.showing }) { [self] ok in
                require(ok && bubble.bubble.full.hasPrefix("お知らせが 4 件"), "L2-b: 出てきたとき、休憩も含めて 4 件が出る（取りこぼさない）：\(bubble.bubble.full)")
                bubble.hide()
            }
            // L2-c（目の休憩：設定でオフ → 別の知らせ → オン）
            step(0.3) { [self] in defaults.set(true, forKey: "eyeBreak"); quiet.call.forced = true; quiet.refreshNow() }
            stepWait(3, { [self] in quiet.holding }) { [self] ok in
                fresh(); companion.breakCheck(idle: 0, elapsedMin: 20)
                require(ok && quiet.pendingCount == 1, "L2-c: （前提）目の休憩が 1 件預かられた（\(state())）")
                defaults.set(false, forKey: "eyeBreak")
                speak("別の知らせ（試験）", hold: 5)
                defaults.set(true, forKey: "eyeBreak")
                require(quiet.pendingCount == 2, "L2-c: 目の休憩をオンに戻すと、目の休憩・別の知らせの 2 件（\(state())）")
                quiet.call.forced = false; quiet.refreshNow()
            }
            stepWait(8, { [self] in !quiet.holding && quiet.pendingCount == 0 && bubble.showing }) { [self] ok in
                require(ok && bubble.bubble.full.hasPrefix("お知らせが 2 件"), "L2-c: 終わったあと、目の休憩も含めて 2 件が出る：\(bubble.bubble.full)")
                bubble.hide(); defaults.set(false, forKey: "eyeBreak")
            }

            step(0.2) { [self] in
                print("OK live polish（\(String(format: "%.1f", Date().timeIntervalSince(started))) 秒）")
                exit(0)
            }
