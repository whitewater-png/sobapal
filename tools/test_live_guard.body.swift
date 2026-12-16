            let started = Date()
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")

            // ===== 案 7 通話中は静かに =====
            quiet.zoomRunning = { false }
            quiet.call.forced = nil
            quiet.refreshNow(); wait(0.45)
            require(quiet.reason != "通話中", "guard7: 機器が使われていなければ「通話中」にならない")
            quiet.call.forced = true; quiet.refreshNow(); wait(0.45)
            require(quiet.holding && quiet.reason == "通話中", "guard7: 通話中を外から与えると holding と reason が変わる")
            require(quiet.statusText?.contains("通話中") == true, "guard7: メニューの 1 行に理由が出る")
            speak("通話中のテスト", hold: 5)
            require(quiet.statusText?.contains("お知らせ 1 件") == true, "guard7: 通話中は知らせを預かる")
            quiet.call.forced = false; quiet.refreshNow(); wait(0.45)
            require(quiet.reason != "通話中", "guard7: 通話が終わると reason が戻る")
            quiet.call.forced = true; defaults.set(false, forKey: "quietCall"); quiet.refreshNow(); wait(0.45)
            require(quiet.reason != "通話中", "guard7: 設定 quietCall をオフにすると通話中でも黙らない")
            defaults.set(true, forKey: "quietCall"); quiet.call.forced = nil
            quiet.call.stopListening()
            require(!quiet.call.listening, "guard7: 通知の受け取りを止められる")
            quiet.call.startListening { }
            require(quiet.call.listening, "guard7: 通知の受け取りを始められる（CoreAudio / CoreMediaIO）")
            quiet.call.stopListening()

            // ===== 案 3 邪魔しないモードの全プロセス走査は Zoom が起動しているときだけ =====
            let c0 = quiet.scanCount
            quiet.zoomRunning = { false }; quiet.refreshNow(); wait(0.45)
            require(quiet.scanCount == c0, "guard3: Zoom が起動していないときは走査しない")
            quiet.zoomRunning = { true }; quiet.refreshNow(); wait(0.45)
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
            let runSession = "run-\(pid)"                  // --run の CLI は生きている pid でないと数えない（査読 G1）。ここでは自分の pid
            signals.inject("work", session: "auto:4242"); signals.inject("work", session: "cc-test-1")
            require(!awake.holding && !mine(assertions()), "guard8: 自動見張り・Claude Code では持たない")
            signals.inject("work", session: wid)
            require(awake.holding && awake.statusText != nil, "guard8: 見張りを 1 つ作ると持つ")
            require(mine(assertions()), "guard8: pmset -g assertions に確認用アプリの pid の行（PreventUserIdleSystemSleep・deskpet: watching）が出る")
            require(menuHas("スリープを止めています（見張り中）"), "guard8: 「作業と今日の記録」に 1 行出る")
            signals.inject("work", session: runSession)
            require(awake.acquireCount == 1, "guard8: 見張りが増えても assertion は 1 つのまま")
            signals.inject("idle", session: wid)
            require(awake.holding, "guard8: 見張りが残っているあいだは持ち続ける")
            signals.inject("idle", session: runSession)
            require(!awake.holding && !mine(assertions()), "guard8: 見張りを消すと放す（pmset の行も消える）")
            require(!menuHas("スリープを止めています（見張り中）"), "guard8: 放すとメニューの行も消える")
            defaults.set(false, forKey: "awakeWhileWatching")
            signals.inject("work", session: "pid-4321")
            require(!awake.holding && !mine(assertions()), "guard8: 設定 awakeWhileWatching をオフにすると持たない")
            defaults.set(true, forKey: "awakeWhileWatching"); awake.reevaluate()
            require(awake.holding && mine(assertions()), "guard8: オンに戻すと（見張りが残っていれば）持つ")
            let unread0 = inbox.unread
            awake.reevaluate(now: AwakeClock.continuous() + 3 * 3600 + 5)
            require(!awake.holding && !mine(assertions()) && inbox.unread == unread0 + 1, "guard8: 3 時間たったら放して、知らせる")
            awake.reevaluate(now: AwakeClock.continuous() + 3 * 3600 + 10)
            require(!awake.holding, "guard8: 3 時間で放した後は、同じ見張りのあいだ持ち直さない")
            signals.inject("idle", session: "pid-4321"); signals.inject("work", session: "pid-4322")
            require(awake.holding, "guard8: 見張りが全部なくなったあとの新しい見張りではまた持つ")
            awake.batteryProvider = { AwakePure.Battery(percent: 12, onBattery: true) }
            awake.reevaluate()
            require(!awake.holding && !mine(assertions()), "guard8: 電池駆動で 20% 未満なら放す")
            signals.inject("idle", session: "pid-4322")
            awake.batteryProvider = { nil }
            require(!awake.holding && !mine(assertions()), "guard8: 後始末（assertion は残っていない）")

            // ===== 案 10 ネットの切断と復帰 =====
            let netWatch = NetWatch(app: self)             // 起動時に動き出している本物の監視とは別の、時計を差し替えた監視
            var fake = 1000.0
            netWatch.clock = { fake }
            let n0 = netWatch.noticeCount
            netWatch.pathChanged(true); netWatch.pathChanged(false)
            fake = 1005; netWatch.evaluate()
            require(netWatch.noticeCount == n0, "guard10: 切れて 5 秒では言わない")
            fake = 1010.5; netWatch.evaluate()
            require(netWatch.noticeCount == n0 + 1 && netWatch.lastNotice.contains("切れた"), "guard10: 10 秒以上切れたら「ネットが切れたみたいです」")
            netWatch.pathChanged(true)
            require(netWatch.noticeCount == n0 + 2 && netWatch.lastNotice.contains("つながりました"), "guard10: 戻ったら「つながりました」")
            quiet.call.forced = true; quiet.refreshNow(); wait(0.45)
            require(quiet.holding, "guard10: （前提）邪魔しないモード中")
            fake = 2000; netWatch.pathChanged(false); fake = 2011; netWatch.evaluate()
            require(netWatch.noticeCount == n0 + 2, "guard10: 邪魔しないモード中は「切れた」を言わない")
            require(quiet.statusText?.contains("お知らせ 0 件") == true, "guard10: 言わなかった知らせは預けない")
            netWatch.pathChanged(true)
            require(netWatch.noticeCount == n0 + 2, "guard10: 捨てた切断が戻っても言わない")
            quiet.call.forced = nil; quiet.refreshNow(); wait(1.15)
            hidePet(minutes: 5)
            fake = 3000; netWatch.pathChanged(false); fake = 3011; netWatch.evaluate(); netWatch.pathChanged(true)
            require(netWatch.noticeCount == n0 + 2, "guard10: キャラを隠している間は言わない")
            revealPet()
            fake = 4000; netWatch.pathChanged(false); fake = 4004; netWatch.didWake(); fake = 4020; netWatch.evaluate()
            require(netWatch.noticeCount == n0 + 2, "guard10: スリープ復帰後 30 秒は言わない")
            fake = 4035; netWatch.evaluate()
            require(netWatch.noticeCount == n0 + 3, "guard10: 30 秒たってもまだ切れていれば言う")
            netWatch.pathChanged(true)
            require(netWatch.noticeCount == n0 + 4 && netWatch.lastNotice.contains("つながりました"), "guard10: 復帰後 30 秒を過ぎて戻ったら「つながりました」")
            defaults.set(false, forKey: "netNotice")
            fake = 5000; netWatch.pathChanged(false); fake = 5011; netWatch.evaluate(); netWatch.pathChanged(true)
            require(netWatch.noticeCount == n0 + 4, "guard10: 設定 netNotice をオフにすると言わない")
            defaults.set(true, forKey: "netNotice")
            require(self.netWatch.running, "guard10: 起動時に NWPathMonitor が動いている")

            // ===== 案 29 充電器に反応 =====
            let charger = ChargerWatch(app: self)
            var f = 5000.0
            charger.clock = { f }
            let cc0 = charger.noticeCount
            charger.evaluate(plugged: false)
            f = 5100; charger.evaluate(plugged: true)
            require(charger.noticeCount == cc0 + 1 && charger.lastNotice == "ありがとうございます。", "guard29: つないだら「ありがとうございます」")
            f = 5110; charger.evaluate(plugged: false)
            require(charger.noticeCount == cc0 + 1, "guard29: 30 秒以内の抜き差しは無視")
            f = 5300; charger.evaluate(plugged: true); charger.evaluate(plugged: true)
            f = 5400; charger.evaluate(plugged: false)
            require(charger.noticeCount == cc0 + 3 && charger.lastNotice == "いってらっしゃい。", "guard29: 外したら「いってらっしゃい」")
            quiet.call.forced = true; quiet.refreshNow(); wait(0.45)
            f = 5500; charger.evaluate(plugged: true)
            require(charger.noticeCount == cc0 + 3 && quiet.statusText?.contains("お知らせ 0 件") == true, "guard29: 邪魔しないモード中は言わない（預けない）")
            quiet.call.forced = nil; quiet.refreshNow(); wait(1.15)
            hidePet(minutes: 5); f = 5600; charger.evaluate(plugged: false); revealPet()
            require(charger.noticeCount == cc0 + 3, "guard29: キャラを隠している間は言わない")
            require(self.charger.listening == (MacProbe.battery() != nil), "guard29: 電池のある Mac だけ電源の通知を受ける（起動時に始まっている）")
            let noBattery = ChargerWatch(app: self); noBattery.hasBattery = { false }; noBattery.start()
            require(!noBattery.listening, "guard29: 電池の無い Mac では何もしない")

            // ===== 案 12 ダウンロードが終わったら知らせる（既定オフ） =====
            let dl = DownloadWatch.folder
            require(dl.path.contains("deskpet-check"), "guard12: 試験では一時フォルダを見る（本物の ~/Downloads は見ない）")
            require(!downloads.running, "guard12: 既定ではフォルダを見ない（downloadNotice は既定オフ）")
            downloads.tickSeconds = 0.4                      // 5 秒おきの見直しを 0.4 秒に縮めて、何度も見直しても二重に言わないことを確かめる
            defaults.set(true, forKey: "downloadNotice"); downloads.apply(); wait(0.4)
            require(downloads.running && downloads.watching, "guard12: オンにするとフォルダを見る")
            let fm = FileManager.default
            let part = dl.appendingPathComponent("movie.zip.crdownload"), whole = dl.appendingPathComponent("movie.zip")
            try! Data(count: 100).write(to: part); wait(0.6)
            require(downloads.noticeCount == 0, "guard12: 途中のあいだは言わない")
            try! fm.moveItem(at: part, to: whole); wait(0.8)
            require(downloads.noticeCount == 1 && downloads.lastNotice == "ダウンロードが終わりました：movie.zip", "guard12: 途中ファイルが消えて本体ができたら 1 回知らせる")
            let cancel = dl.appendingPathComponent("gone.zip.part")
            try! Data(count: 10).write(to: cancel); wait(0.4); try! fm.removeItem(at: cancel); wait(0.8)
            require(downloads.noticeCount == 1, "guard12: 取り消し（本体ができない）は言わない")
            wait(1.6)
            require(downloads.noticeCount == 1, "guard12: 定期の見直しが何度走っても二重に言わない")
            defaults.set(false, forKey: "downloadNotice"); downloads.apply(); wait(0.2)
            require(!downloads.running && !downloads.watching, "guard12: オフにするとフォルダを見なくなる")
            let part2 = dl.appendingPathComponent("late.zip.crdownload")
            try! Data(count: 10).write(to: part2); wait(0.3); try! fm.moveItem(at: part2, to: dl.appendingPathComponent("late.zip")); wait(0.6)
            require(downloads.noticeCount == 1, "guard12: オフのあいだに終わったものは言わない")
            for n in try! fm.contentsOfDirectory(atPath: dl.path) { try? fm.removeItem(at: dl.appendingPathComponent(n)) }

            // 設定画面（「お知らせ」のカード）を画像にする
            let model = studio.model
            let host = NSHostingView(rootView: StudioView(m: model))
            host.frame = NSRect(x: 0, y: 0, width: 780, height: 980)
            let sw = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            sw.contentView = host
            model.page = .watch
            wait(0.2); host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) { try? data.write(to: URL(fileURLWithPath: "build/live-guard-watch.png")) }
            }

            print("OK live guard", String(format: "%.1f 秒", Date().timeIntervalSince(started))); exit(0)
