            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")

            // ===== 案 7 通話中は静かに =====
            quiet.zoomRunning = { false }
            quiet.call.forced = nil
            quiet.refreshNow(); wait(0.6)
            require(quiet.reason != "通話中", "guard7: 機器が使われていなければ「通話中」にならない")
            quiet.call.forced = true; quiet.refreshNow(); wait(0.6)
            require(quiet.holding && quiet.reason == "通話中", "guard7: 通話中を外から与えると holding と reason が変わる")
            require(quiet.statusText?.contains("通話中") == true, "guard7: メニューの 1 行に理由が出る")
            speak("通話中のテスト", hold: 5)
            require(quiet.statusText?.contains("お知らせ 1 件") == true, "guard7: 通話中は知らせを預かる")
            quiet.call.forced = false; quiet.refreshNow(); wait(0.6)
            require(quiet.reason != "通話中", "guard7: 通話が終わると reason が戻る")
            quiet.call.forced = true; defaults.set(false, forKey: "quietCall"); quiet.refreshNow(); wait(0.6)
            require(quiet.reason != "通話中", "guard7: 設定 quietCall をオフにすると通話中でも黙らない")
            defaults.set(true, forKey: "quietCall"); quiet.call.forced = nil
            quiet.call.stopListening()
            require(!quiet.call.listening, "guard7: 通知の受け取りを止められる")
            quiet.call.startListening { }
            require(quiet.call.listening, "guard7: 通知の受け取りを始められる（CoreAudio / CoreMediaIO）")
            quiet.call.stopListening()

            // ===== 案 3 邪魔しないモードの全プロセス走査は Zoom が起動しているときだけ =====
            let c0 = quiet.scanCount
            quiet.zoomRunning = { false }; quiet.refreshNow(); wait(0.6)
            require(quiet.scanCount == c0, "guard3: Zoom が起動していないときは走査しない")
            quiet.zoomRunning = { true }; quiet.refreshNow(); wait(0.6)
            require(quiet.scanCount == c0 + 1, "guard3: Zoom が起動していれば走査する")

            // ===== 案 3 自動見張りの間引き =====
            autoWatch.enabled = true; autoWatch.start()
            require(autoWatch.interval == 5, "guard3: 自動見張りは最初 5 秒おき")
            let t0 = Date().timeIntervalSince1970
            for i in 0..<6 { autoWatch.apply([], now: t0 + Double(i)) }
            require(autoWatch.interval == 15, "guard3: 空振りが続くと 15 秒おき")
            for i in 0..<6 { autoWatch.apply([], now: t0 + 10 + Double(i)) }
            require(autoWatch.interval == 30, "guard3: さらに続くと 30 秒おき")
            autoWatch.apply([ProcReader.Seen(pid: 99_999, name: "ffmpeg", isApp: false, start: t0 - 3, cpu: 0)], now: t0 + 20)
            require(autoWatch.interval == 5, "guard3: 対象が見つかると 5 秒おきに戻る")
            autoWatch.apply([], now: t0 + 25)
            autoWatch.enabled = false

            // ===== 案 8 見張り中は Mac を眠らせない =====
            func assertions() -> String {
                let pr = Process(); pr.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); pr.arguments = ["-g", "assertions"]
                let pipe = Pipe(); pr.standardOutput = pipe
                do { try pr.run() } catch { return "" }
                let data = pipe.fileHandleForReading.readDataToEndOfFile(); pr.waitUntilExit()
                return String(decoding: data, as: UTF8.self)
            }
            let pid = ProcessInfo.processInfo.processIdentifier
            func mine(_ out: String) -> Bool {
                out.split(separator: "\n").contains { $0.contains("pid \(pid)(") && $0.contains("PreventUserIdleSystemSleep") && $0.contains("named: \"\(AwakeBox.assertionName)\"") }
            }
            func menuHas(_ title: String) -> Bool {
                func find(_ m: NSMenu) -> Bool { m.items.contains { $0.title == title || ($0.submenu.map(find) ?? false) } }
                return find(makeMenu())
            }
            awake.batteryProvider = { nil }
            require(!mine(assertions()), "guard8: 見張りが無いときは assertion を持たない")
            let wid = "drop:" + UUID().uuidString
            signals.inject("work", session: "auto:4242"); signals.inject("work", session: "cc-test-1"); signals.inject("work", session: "drop:縮小:1")
            require(!awake.holding && !mine(assertions()), "guard8: 自動見張り・Claude Code・ドロップの動作では持たない")
            signals.inject("work", session: wid)
            require(awake.holding && awake.statusText != nil, "guard8: 見張りを 1 つ作ると持つ")
            require(mine(assertions()), "guard8: pmset -g assertions に確認用アプリの pid の行（PreventUserIdleSystemSleep・deskpet: watching）が出る")
            require(menuHas("スリープを止めています（見張り中）"), "guard8: 「作業と今日の記録」に 1 行出る")
            signals.inject("work", session: "run-99999")
            require(awake.acquireCount == 1, "guard8: 見張りが増えても assertion は 1 つのまま")
            signals.inject("idle", session: wid)
            require(awake.holding, "guard8: 見張りが残っているあいだは持ち続ける")
            signals.inject("idle", session: "run-99999")
            require(!awake.holding && !mine(assertions()), "guard8: 見張りを消すと放す（pmset の行も消える）")
            require(!menuHas("スリープを止めています（見張り中）"), "guard8: 放すとメニューの行も消える")
            defaults.set(false, forKey: "awakeWhileWatching")
            signals.inject("work", session: "pid-4321")
            require(!awake.holding && !mine(assertions()), "guard8: 設定 awakeWhileWatching をオフにすると持たない")
            defaults.set(true, forKey: "awakeWhileWatching"); awake.reevaluate()
            require(awake.holding && mine(assertions()), "guard8: オンに戻すと（見張りが残っていれば）持つ")
            let unread0 = inbox.unread
            awake.reevaluate(now: Date().addingTimeInterval(3 * 3600 + 5))
            require(!awake.holding && !mine(assertions()) && inbox.unread == unread0 + 1, "guard8: 3 時間たったら放して、知らせる")
            awake.reevaluate(now: Date().addingTimeInterval(3 * 3600 + 10))
            require(!awake.holding, "guard8: 3 時間で放した後は、同じ見張りのあいだ持ち直さない")
            signals.inject("idle", session: "pid-4321"); signals.inject("work", session: "pid-4322")
            require(awake.holding, "guard8: 見張りが全部なくなったあとの新しい見張りではまた持つ")
            awake.batteryProvider = { AwakePure.Battery(percent: 12, onBattery: true) }
            awake.reevaluate()
            require(!awake.holding && !mine(assertions()), "guard8: 電池駆動で 20% 未満なら放す")
            signals.inject("idle", session: "pid-4322")
            awake.batteryProvider = { nil }
            require(!awake.holding && !mine(assertions()), "guard8: 後始末（assertion は残っていない）")

            // 設定画面（「お知らせ」のカード）を画像にする
            let model = studio.model
            let host = NSHostingView(rootView: StudioView(m: model))
            host.frame = NSRect(x: 0, y: 0, width: 780, height: 700)
            let sw = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            sw.contentView = host
            model.page = .watch
            wait(0.2); host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) { try? data.write(to: URL(fileURLWithPath: "build/live-guard-watch.png")) }
            }

            print("OK live guard"); exit(0)
