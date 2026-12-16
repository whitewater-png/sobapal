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
