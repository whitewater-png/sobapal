// Meltype と一緒に動く（MeltypeLink.swift）の画面での確認。本物の「動いているアプリの一覧」は、10 の手順だけ読む（ほかは probeBundleIDs で差し替える）
            func wait(_ s: Double) { let end = Date().addingTimeInterval(s); while Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) } }
            idleTimer?.invalidate(); chatTimer?.invalidate()
            let ml = meltypeLink
            ml.stop()                                                     // 本物の 3 秒の見張りを止め、ここで tick を呼ぶ
            let mid = MeltypeLinkLogic.bundleID
            var running = true
            ml.probeBundleIDs = { running ? [nil, "com.apple.finder", mid] : [nil, "com.apple.finder"] }
            func pass() { wait(MeltypeLinkLogic.graceSeconds + 0.5); ml.tick(); wait(0.2) }   // 猶予を過ぎるまで待って見張る
            // 1. オフ：Meltype がいなくても出たまま
            defaults.set(false, forKey: "withMeltype"); running = false; mo.refresh(); ml.tick(); wait(0.2)
            require(panel.isVisible && !ml.away && !petHidden, "オフなら Meltype がいなくても出たまま")
            // 2. オンにした直後：Meltype が動いていれば出たまま（一覧を読む前に隠れない）
            running = true; defaults.set(true, forKey: "withMeltype"); mo.refresh(); wait(0.2)
            require(panel.isVisible && !ml.away, "オンにした直後、Meltype が動いていれば出たまま")
            // 3. Meltype がいなくなっても、猶予（15 秒）の間は出たまま
            running = false; ml.tick(); wait(0.2)
            require(panel.isVisible && !ml.away, "いなくなってすぐは隠れない")
            pass()
            require(!panel.isVisible && ml.away && petHidden && mo.concealed, "猶予を過ぎたら隠れる（呼び戻すの扱い）")
            // 4. Meltype が戻れば出る
            running = true; ml.tick(); wait(0.2)
            require(panel.isVisible && !ml.away && !petHidden, "Meltype が戻れば出る")
            // 5. もう一度いなくなれば、猶予ののち隠れる
            running = false; ml.tick(); pass()
            require(!panel.isVisible, "また隠れる")
            // 6. 手で呼び戻す（メニュー・ショートカットと同じ入口）と、Meltype がいなくても出る。次の見張りでも隠れ直さない
            revealPet(); wait(0.2); ml.tick(); wait(0.2)
            require(panel.isVisible && !ml.away, "呼び戻すと出て、そのまま")
            // 7. Meltype を一度見つけると呼び戻しは終わり、いなくなれば猶予ののち隠れる
            running = true; ml.tick(); running = false; ml.tick(); pass()
            require(!panel.isVisible && ml.away, "Meltype を見たあとは、また隠れる")
            // 8. 時間で隠したものが戻るとき（タイマーが呼ぶ mo.reveal）は、Meltype がいなければ隠れたまま
            hidePet(minutes: 30); wait(0.2); mo.reveal(); wait(0.2); ml.tick(); wait(0.2)
            require(!panel.isVisible && ml.away && !mo.hidden, "時間で隠したのが戻っても、Meltype がいなければ隠れたまま")
            // 9. 機能オンのまま手で「ずっと」隠すと、Meltype が戻っても勝手に出ない
            running = true; ml.tick(); wait(0.2)
            require(panel.isVisible, "（前提）Meltype が戻って出ている")
            hidePet(minutes: 0); wait(0.2)
            running = false; ml.tick(); pass(); running = true; ml.tick(); wait(0.2)
            require(!panel.isVisible && petHidden && mo.hidden, "手で「ずっと」隠したのは、Meltype が戻っても出ない")
            revealPet(); wait(0.2)
            require(panel.isVisible, "呼び戻せる")
            // 10. 本物の一覧を読む経路：差し替えを外して 1 回見張る（いま Meltype が動いているかは Mac 次第なので、答えは本物の一覧と比べる）
            ml.probeBundleIDs = nil; ml.tick(); wait(0.2)
            let real = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == mid }
            require(ml.running == real, "本物の一覧を読む（running=\(ml.running) real=\(real)）")
            if !real { print("SKIP 本物の一覧から Meltype を見つける（この Mac でいま Meltype が動いていないので、見つける側は確かめていない）") }
            // 11. オフにすれば、いなくても出る
            ml.probeBundleIDs = { [nil] }
            defaults.set(false, forKey: "withMeltype"); mo.refresh(); wait(0.2)
            require(panel.isVisible && !ml.away && !petHidden, "オフに戻すと出る")
