            // 入力欄のそばへ行く（TypeFollow.swift）の画面での確認。本物の入力欄・本物の回数・本物の許可を使わない（差し替える）
            func wait(_ s: Double) { let end = Date().addingTimeInterval(s); while Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) } }
            func near(_ a: CGPoint, _ b: CGPoint, _ d: CGFloat = 2) -> Bool { hypot(a.x - b.x, a.y - b.y) <= d }
            func saved() -> CGPoint? { (defaults.array(forKey: "position") as? [Double]).map { CGPoint(x: $0[0], y: $0[1]) } }
            idleTimer?.invalidate(); chatTimer?.invalidate()             // ひとりでに歩き出さないように
            let tf = typeFollow
            tf.stop()                                                     // 本物の 1 秒の見張りを止める（ここで tick を直接呼ぶ。混ざると回数の差を先に読まれる）
            guard let vis = petScreen?.visibleFrame, let mh = NSScreen.screens.first?.frame.height else { print("FAIL no screen"); exit(1) }
            var count: UInt32 = 1000, clock = 5000.0, trusted = true, readsSeen = 0
            var result: TypeFollowRead = .none
            tf.counter = { count }; tf.now = { clock }; tf.trusted = { trusted }
            tf.reader = { readsSeen += 1; return result }
            func typeKeys(_ n: UInt32 = 3) { count += n }
            func settle() {                                                     // 跳ぶ・着地の動き（跳ねる 1 回）が終わるまで待つ（その間は新しく動き出さない門）
                let w = Date(); while (tf.flying || scene.motion != .idle) && Date().timeIntervalSince(w) < 4 { wait(0.05) }
            }
            func step(_ dt: Double = 1) {                                       // 1 回の見張り＋（読んだなら）読み取りの返りを待つ
                settle()
                clock += dt; tf.tick()
                // 着地の動きの残りなどで、門が一瞬だけ閉じていたら、見張りをやり直す（ふだんも、打ち続けていれば次の回に読む）
                var tries = 0
                while tf.skipped.hasPrefix("gate:") && tries < 15 { tries += 1; wait(0.2); clock += 0.05; tf.tick() }
                let w = Date(); while tf.handled < tf.reads && Date().timeIntervalSince(w) < 3 { wait(0.02) }
                wait(0.05)
                if ProcessInfo.processInfo.environment["TF_DEBUG"] != nil { print("DBG step clock=\(clock) count=\(count) reads=\(tf.reads) handled=\(tf.handled) moves=\(tf.moves) skipped=\(tf.skipped) home=\(tf.home != nil) flying=\(tf.flying)") }
            }
            // 欄：キャラのいる画面の中ほど（Cocoa で置いて、AX の座標に直して渡す）
            let fieldCocoa = CGRect(x: vis.minX + 200, y: vis.midY, width: 300, height: 24)
            let fieldAX = CGRect(x: fieldCocoa.minX, y: mh - fieldCocoa.maxY, width: fieldCocoa.width, height: fieldCocoa.height)
            let expected = CGPoint(x: fieldCocoa.maxX + TypeFollowLogic.gap, y: fieldCocoa.minY)
            func focus(_ f: CGRect = fieldAX, pid: pid_t = 4242) -> TypeFollowRead { .focus(TypeFollowFocus(pid: pid, frame: f, caret: nil)) }

            // 家の場所（右下のほう）
            movePet(to: CGPoint(x: vis.maxX - petSize.width - 60, y: vis.minY)); savePosition()
            let home0 = petOrigin
            // 1. オフのあいだは、回数も入力欄も読まない
            defaults.set(false, forKey: "typeFollow")
            result = focus(); typeKeys(); step(); typeKeys(); step()
            require(readsSeen == 0 && tf.moves == 0 && near(petOrigin, home0), "オフのあいだは読まず、動かない")
            // 2. オン：打ち始めると、欄の右横へ跳ぶ
            defaults.set(true, forKey: "typeFollow"); defaults.set(true, forKey: "typeFollowBack")
            step(); typeKeys(1); step()
            require(readsSeen == 0, "2 秒に 3 回より少なければ読まない（ショートカットなど）")
            typeKeys(3); step(); wait(1.0)
            require(readsSeen == 1 && tf.moves == 1, "打ち始めると、入力欄を 1 回読んで、動く（reads=\(readsSeen) moves=\(tf.moves)）")
            require(near(petOrigin, expected), "欄の右横（右はし＋16、足もとは欄の下はし）に着く（\(petOrigin) / \(expected)）")
            require(tf.home != nil && near(tf.home!.origin, home0), "戻る先は、動く直前の場所")
            // 3. そばにいる間の保存（散歩を止める・終了と同じ savePosition）は、戻る先を書く
            savePosition(); require(saved().map { near($0, home0) } == true, "そばにいる間の保存は、戻る先（home）を書く")
            stopStroll(); require(saved().map { near($0, home0) } == true, "散歩を止めたときの保存も、戻る先を書く")
            // 4. 散歩を休む
            require(tf.holding, "そばにいる間は holding（散歩・窓への飛び乗りを休む）")
            settle()                                                       // 着地の動きが終わってから（ほかの門で止まっているのを、散歩を休んだと見誤らない）
            require(scene.motion == .idle && scene.rest == .idle && !mo.reduced && !perch.inFlight, "（準備）散歩のほかの門は開いている")
            stroll(force: true); require(!strolling, "そばにいる間は散歩しない")
            // 5. 同じ欄で打ち続けても、120pt 以内なら動かない
            typeKeys(3); step(2); typeKeys(3); step(); wait(0.3)
            require(tf.moves == 1, "同じ欄では動き直さない（moves=\(tf.moves)）")
            // 6. パスワード欄・入力が守られている最中：読んでも動かない（そばにいるなら、そのまま）
            result = .secure; typeKeys(3); step(2); wait(0.3)
            require(tf.moves == 1 && near(petOrigin, expected), "パスワード欄では動かない")
            // 7. 自分（Deskpet）の欄では動かない
            let other = CGRect(x: fieldAX.minX, y: fieldAX.minY - 300, width: 300, height: 24)
            result = focus(other, pid: getpid()); typeKeys(3); step(2); wait(0.3)
            require(tf.moves == 1, "Deskpet 自身の欄では動かない")
            // 7b. 読んでいる間にパスワード欄へ移った（動く直前に、入力が守られている）：別の欄でも動かない
            tf.secureInput = { true }
            result = focus(other); typeKeys(3); step(2); wait(0.3)
            require(tf.moves == 1 && tf.skipped == "late", "読み終わって動く直前に、入力が守られていたら動かない（skipped=\(tf.skipped)）")
            tf.secureInput = { false }
            // 8. 許可が外れたら読まない。でも、30 秒たてば戻る
            trusted = false; let before = readsSeen
            result = focus(other); typeKeys(3); step(2); wait(0.3)
            require(readsSeen == before && tf.moves == 1, "許可が無ければ読まない")
            step(31); wait(1.2)
            require(tf.returns == 1 && near(petOrigin, home0) && tf.home == nil, "許可が無くても、30 秒打たなければ元の場所へ戻る（\(petOrigin) / \(home0)）")
            require(saved().map { near($0, home0) } == true, "戻ったら、元の場所が保存されている")
            trusted = true
            // 9. 別の欄へ移ると動く（1.5 秒より後）
            result = focus(); typeKeys(3); step(2); wait(1.0)
            require(tf.moves == 2 && near(petOrigin, expected), "もう一度打つと、また動く（skipped=\(tf.skipped) moves=\(tf.moves) reads=\(tf.reads) handled=\(tf.handled) gates=\(tf.gatesOpen()) quiet=\(quiet.holding) concealed=\(mo.concealed) reduced=\(mo.reduced) motion=\(scene.motion) rest=\(scene.rest) sleep=\(scene.sleeping) perch=\(perch.inFlight) peek=\(peek.waiting) drag=\(view.dragging) pressed=\(view.pressed)）")
            result = focus(other); typeKeys(3); step(2)
            let fs = Date(); while tf.flying && Date().timeIntervalSince(fs) < 5 { wait(0.05) }
            print("INFO 跳ぶのにかかった時間 \(String(format: "%.2f", Date().timeIntervalSince(fs))) 秒")
            require(tf.moves == 3 && !near(petOrigin, expected), "欄が変わると、そちらへ動く（skipped=\(tf.skipped) moves=\(tf.moves) reads=\(tf.reads) handled=\(tf.handled) gate=\(tf.closedGate() ?? "-")）")
            // 9b. 跳んでいる途中で、ほかの動き（呼ぶ・画面を移る）が始まったら：跳びを止め、跳ぶ姿を残さず、戻る先を忘れる
            let yFrom = petOrigin.y, yTo = expected.y
            result = focus(); typeKeys(3); step(2)
            let fly0 = Date(); while !tf.flying && Date().timeIntervalSince(fly0) < 2 { wait(0.02) }
            require(tf.flying, "（準備）跳び始めた")
            let up = Date(); while scene.airHeight < 20 && tf.flying && Date().timeIntervalSince(up) < 1 { wait(0.01) }   // 放物線で持ち上がっている途中で止める
            require(scene.airHeight >= 20, "（準備）持ち上がっている途中（airHeight=\(scene.airHeight)）")
            tf.cancelFlight()
            require(petOrigin.y >= min(yFrom, yTo) - 0.5 && petOrigin.y <= max(yFrom, yTo) + 0.5, "途中で止めたら、持ち上げ分を下ろす（空中の高さのまま残さない。y=\(petOrigin.y) \(yFrom)〜\(yTo)）")
            require(!tf.flying && scene.motion != .jumping && tf.home == nil && scene.airHeight == 0, "ほかの動きが始まったら、跳びを止めて、跳ぶ姿を残さず、戻る先を忘れる（motion=\(scene.motion)）")
            settle(); movePet(to: home0); savePosition()
            // 9c. 読んでいる間にほかの動きが始まったら、読んだ結果は捨てる
            result = focus(other); typeKeys(3); clock += 2; tf.tick(); tf.cancelFlight()
            let w9 = Date(); while tf.handled < tf.reads && Date().timeIntervalSince(w9) < 3 { wait(0.02) }
            wait(0.2)
            require(tf.skipped == "cancelled" && !tf.flying && near(petOrigin, home0), "読んでいる間にほかの動きが始まったら、その結果では動かない（skipped=\(tf.skipped)）")
            result = focus(other); typeKeys(3); step(2); settle()
            // 10. ほかの何か（つかんで動かした など）が動かしたら、戻る先を忘れて戻らない
            let moved = CGPoint(x: vis.minX + 40, y: vis.minY); movePet(to: moved)
            step(1); require(tf.home == nil, "ほかの何かが動かしたら、戻る先を忘れる（flying=\(tf.flying) placed=\(String(describing: tf.placed)) now=\(petOrigin) moved=\(moved)）")
            step(31); wait(1.0); require(near(petOrigin, moved) && tf.returns == 1, "忘れたあとは戻らない")
            savePosition(); require(saved().map { near($0, moved) } == true, "その場所が保存される")
            // 11. 戻るのを切ると、30 秒たってもその場に残り、そこが保存される
            defaults.set(false, forKey: "typeFollowBack")
            result = focus(); typeKeys(3); step(2); wait(1.0)
            let stay = petOrigin
            require(tf.moves == 6 && near(stay, expected), "戻らない設定でも、打てば動く（moves=\(tf.moves)）")
            step(31); wait(0.5)
            require(near(petOrigin, stay) && tf.home == nil && saved().map { near($0, stay) } == true, "戻らない設定では、その場に残り、そこが保存される")
            defaults.set(true, forKey: "typeFollowBack")
            // 12. つかんでいる間は動き出さない（門）・「じっとしている」では動かない
            movePet(to: home0); savePosition()
            defaults.set(true, forKey: "petStill"); mo.refresh()
            result = focus(); typeKeys(3); step(2); wait(0.5)
            require(tf.moves == 6 && near(petOrigin, home0), "「じっとしている」では動かない")
            defaults.set(false, forKey: "petStill"); mo.refresh()
            // 13. オフにしたら、そばにいれば戻る
            typeKeys(3); step(2); wait(1.0); require(tf.moves == 7 && tf.home != nil, "オンに戻すと、また動く")
            defaults.set(false, forKey: "typeFollow"); step(1); wait(1.2)
            require(tf.home == nil && near(petOrigin, home0), "オフにしたら、元の場所へ戻る")
