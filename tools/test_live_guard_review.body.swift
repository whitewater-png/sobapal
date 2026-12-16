            // 査読 1（review1-guard）の直しの確認。test_live_guard.body.swift とは別の起動にして、1 回 20 秒以内に収める
            let started = Date()
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
            func assertions() -> String {
                let pr = Process(); pr.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); pr.arguments = ["-g", "assertions"]
                let pipe = Pipe(); pr.standardOutput = pipe
                do { try pr.run() } catch { return "" }
                let data = pipe.fileHandleForReading.readDataToEndOfFile(); pr.waitUntilExit()
                return String(decoding: data, as: UTF8.self)
            }
            let pid = ProcessInfo.processInfo.processIdentifier
            func mine() -> Bool { assertions().split(separator: "\n").contains { $0.contains("pid \(pid)(") && $0.contains("named: \"\(AwakeBox.assertionName)\"") } }
            func spawn(_ exe: String, _ args: [String]) -> Process {
                let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
                p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
                try! p.run(); return p
            }
            awake.batteryProvider = { nil }

            // ===== G2・G7 3 時間と電池は、1 分おきのタイマー（ここでは 0.4 秒）の見直しだけで放す =====
            awake.tickInterval = 0.4
            let w1 = "drop:" + UUID().uuidString
            signals.inject("work", session: w1)
            require(awake.holding && awake.timerActive && mine(), "G2: 持つと見直しのタイマーが動く")
            let base = AwakeClock.continuous()
            awake.clock = { base + 3 * 3600 + 5 }
            let unread0 = inbox.unread
            wait(0.9)
            require(!awake.holding && !awake.timerActive && !mine(), "G2: 3 時間たつと、タイマーの見直しだけで放して、タイマーも止まる")
            require(inbox.unread == unread0 + 1, "G2: 3 時間で放したことを知らせる")
            awake.clock = { AwakeClock.continuous() }
            signals.inject("idle", session: w1)
            let w2 = "drop:" + UUID().uuidString
            signals.inject("work", session: w2)
            require(awake.holding && awake.timerActive, "G2: 見張りが全部なくなったあとの新しい見張りで、また持ってタイマーが動く")
            awake.batteryProvider = { AwakePure.Battery(percent: 12, onBattery: true) }
            wait(0.9)
            require(!awake.holding && !awake.timerActive && !mine(), "G2: 電池 20% 未満も、タイマーの見直しだけで放して、タイマーも止まる")
            awake.batteryProvider = { nil }
            signals.inject("idle", session: w2)
            let w3 = "drop:" + UUID().uuidString
            signals.inject("work", session: w3)
            require(awake.holding && awake.timerActive, "G2: （前提）持った")
            signals.inject("idle", session: w3)
            require(!awake.holding && !awake.timerActive, "G2: 見張りが無くなったらタイマーも無い")
            let probeBox = AwakeBox(app: self)
            let c1 = probeBox.clock(), c2 = probeBox.clock()
            require(c2 >= c1 && abs(c1 - AwakeClock.continuous()) < 2 && c1 < 1_000_000_000, "G7: 3 時間は壁時計（Date）でなく、単調に進む時計で数える")

            // ===== G5 assertion が作れなかったとき =====
            let origCreate = awake.createAssertion
            awake.createAssertion = { nil }
            signals.inject("work", session: "pid-777")
            require(!awake.holding && !awake.timerActive, "G5: assertion が作れなかったら、見直しのタイマーも動かさない")
            signals.inject("idle", session: "pid-777")
            awake.createAssertion = origCreate

            // ===== G1 見張りを送っている CLI が消えたら数えない =====
            let dead = spawn("/usr/bin/true", []); dead.waitUntilExit()
            let dp = dead.processIdentifier
            signals.inject("work", session: "run-\(dp)"); signals.inject("work", session: "file-\(dp)")
            require(signals.requestedWatchCount == 0 && !awake.holding, "G1: もう居ないプロセスの run-<pid>・file-<pid> は数えない")
            signals.inject("work", session: "pid-\(dp)")
            require(signals.requestedWatchCount == 1 && awake.holding, "G1: pid-<pid> は見張り先の pid なので、居なくても数える（--watch-pid の CLI が終わらせる）")
            signals.inject("idle", session: "pid-\(dp)"); signals.inject("idle", session: "run-\(dp)"); signals.inject("idle", session: "file-\(dp)")
            signals.start()
            let me = Bundle.main.executablePath!
            let rn = spawn(me, ["--run", "--", "sleep", "4"]); wait(0.7)
            require(signals.requestedWatchCount == 1 && awake.holding && mine(), "G1: --run の間は持つ")
            kill(rn.processIdentifier, SIGKILL); rn.waitUntilExit()
            awake.reevaluate()
            require(signals.requestedWatchCount == 0 && !awake.holding && !mine(), "G1: --run を SIGKILL したら、次の見直しで放す（30 分の掃除を待たない）")
            require(AwakeProbe.alive(pid) && !AwakeProbe.alive(dp) && !AwakeProbe.alive(0) && !AwakeProbe.alive(-5), "G1: 生きている・居ない・0 以下の pid の判定")

            // ===== F4・S4 送り主の pid が分からない名前は、外から送られても数えない／--watch-pid も送り主（CLI）の pid を確かめる =====
            require(AwakeProbe.alive(1), "F4: pid 1 は一般ユーザーでは kill(1,0) が EPERM（権限が無くて確かめられない）。そのときは「居る」として扱う")
            let target = spawn("/bin/sleep", ["20"])
            let wp = spawn(me, ["--watch-pid", "\(target.processIdentifier)", "寝ている子"]); wait(0.7)
            require(signals.requestedWatchCount == 1 && awake.holding && mine(), "S4: --watch-pid の間は持つ（名前は pid-<見張り先>-<CLI の pid>）")
            kill(wp.processIdentifier, SIGKILL); wp.waitUntilExit(); awake.reevaluate()
            require(signals.requestedWatchCount == 0 && !awake.holding && !mine(), "S4: --watch-pid の CLI を SIGKILL したら、見張り先が生きていても、次の見直しで放す（30 分の掃除を待たない）")
            target.terminate(); target.waitUntilExit()
            let forged = ["drop:" + UUID().uuidString, "drop:縮小コピー:1", "pid-4321"]
            for s in forged { spawn(me, ["--signal", "work", "--session", s]).waitUntilExit() }
            wait(0.5)
            require(signals.hasWork && signals.requestedWatchCount == 0 && !awake.holding && !mine(), "S4: 外から（--signal）送られた drop:・古い形の pid- は、作業中には見えても、眠らせない数には入れない")
            signals.inject("work", session: forged[0])
            require(signals.requestedWatchCount == 1 && awake.holding && mine(), "S4: 同じ名前でも、アプリの中から入れたもの（ドロップの見張り）は数える")
            for s in forged { signals.inject("idle", session: s) }
            require(signals.requestedWatchCount == 0 && !awake.holding, "S4: 片づけ（中から入れた名前を idle にすると、眠らせない数は 0 に戻る。SIGKILL した CLI の名前は 30 分の掃除まで残るが、数えない）")

            // ===== G6 設定を切ったらすぐ放す（設定画面と同じ経路） =====
            signals.inject("work", session: "pid-4321")
            require(awake.holding, "G6: （前提）持った")
            studio.model.set("awakeWhileWatching", false); wait(0.3)
            require(!awake.holding && !mine() && awake.statusText == nil, "G6: 設定 awakeWhileWatching をオフにすると、1 分待たずにすぐ放す")
            studio.model.set("awakeWhileWatching", true); wait(0.3)
            require(awake.holding && mine(), "G6: オンに戻すとすぐ持つ")
            signals.inject("idle", session: "pid-4321")

            // ===== b ドロップの動作の実行も「自分で頼んだ見張り」 =====
            signals.inject("work", session: "drop:縮小コピー（横 1280）:1")
            require(awake.holding && mine(), "b: ドロップの動作の実行（drop:名前:回数）の間も持つ")
            signals.inject("idle", session: "drop:縮小コピー（横 1280）:1")
            require(!awake.holding && !mine(), "b: 動作が終わったら放す")
            signals.inject("work", session: "auto:4242"); signals.inject("work", session: "cc-x")
            require(!awake.holding, "b: 自動見張り・Claude Code では持たない（変わらず）")
            signals.inject("idle", session: "auto:4242"); signals.inject("idle", session: "cc-x")

            // ===== a 入出力一体の機器（AirPods など）は、プロセスごとの入力でも確かめる =====
            let airpods = [CallPure.Device(name: "AirPods Pro", transport: nil, running: true)]
            require(CallProbe.inUse(audio: { airpods }, cameras: { [] }, processInput: { false }) == false, "a: 機器が使用中でも、どのプロセスも入力していなければ通話中にしない（音楽だけ）")
            require(CallProbe.inUse(audio: { airpods }, cameras: { [] }, processInput: { true }) == true, "a: 機器が使用中で、どこかのプロセスが入力していれば通話中")
            require(CallProbe.inUse(audio: { airpods }, cameras: { [] }, processInput: { nil }) == true, "a: プロセスの値が読めないときは機器の値のまま")
            require(CallProbe.inUse(audio: { [] }, cameras: { [CallPure.Device(name: "FaceTime HDカメラ", transport: nil, running: true)] }, processInput: { false }) == true, "a: カメラが使用中なら、音声の補正に関わらず通話中")
            if #available(macOS 14.2, *) {
                require(CallProbe.anyProcessInput() != nil, "a: macOS 14.2 以降では、プロセスごとの入力を許可なしで読める")
            } else { print("OK a: macOS 14.2 未満（プロセスごとの入力は使わない）") }

            // ===== G8 受け取りは入力のある機器だけ =====
            let inputs = CallProbe.audioInputs().count, allAudio = CallProbe.audioDeviceIDs().count
            print("info: 音声機器 \(allAudio) 台のうち入力あり \(inputs) 台")
            require(quiet.call.listening && quiet.call.audioListenerCount == inputs, "G8: 使用中の受け取りは、入力（マイク）のある機器だけに付ける")

            // ===== G3 走査そのものを数える =====
            quiet.zoomRunning = { false }; quiet.screenScan = { true }
            let s0 = quiet.scanCount
            quiet.refreshNow(); wait(0.5)
            require(quiet.scanCount == s0 && quiet.reason != "画面共有", "G3: Zoom が起動していなければ、走査そのものをしない（差し替えた走査が呼ばれない）")
            quiet.zoomRunning = { true }
            quiet.refreshNow(); wait(0.5)
            require(quiet.scanCount == s0 + 1 && quiet.reason == "画面共有", "G3: Zoom が起動していれば、走査して結果が反映される")
            quiet.screenScan = { false }; quiet.refreshNow(); wait(0.5)
            require(quiet.reason != "画面共有", "G3: 走査の結果が偽なら画面共有でない")
            quiet.zoomRunning = { false }

            // ===== G9 上書き禁止の吹き出し（メモなど）が出ている間は、言わず・言った扱いにもしない =====
            var fake = 1000.0
            let nw = NetWatch(app: self); nw.clock = { fake }
            nw.pathChanged(true)
            speak("メモの知らせ", hold: 30, lock: true)
            require(bubble.locked && guardMuted, "G9: （前提）上書き禁止の吹き出しが出ている")
            let n0 = nw.noticeCount
            nw.pathChanged(false); fake = 1011; nw.evaluate()
            require(nw.noticeCount == n0, "G9: 上書き禁止の吹き出しの間は「切れた」を言わない（言った扱いにもしない）")
            bubble.hide()
            require(!bubble.locked, "G9: （前提）吹き出しを消した")
            nw.pathChanged(true)
            require(nw.noticeCount == n0, "G9: 言っていない切断が戻っても「つながりました」だけが出ることはない")
            speak("メモの知らせ", hold: 30, lock: true)
            var cf = 5000.0
            let cw = ChargerWatch(app: self); cw.clock = { cf }
            cw.evaluate(plugged: false); cf = 5100; cw.evaluate(plugged: true)
            require(cw.noticeCount == 0, "G9: 上書き禁止の吹き出しの間は、充電器のひとことも言わない")
            bubble.hide()

            // ===== G10 充電器：スリープ復帰後 30 秒は言わない（状態は覚える） =====
            let gw = ChargerWatch(app: self)
            var gf = 100.0; gw.clock = { gf }
            gw.evaluate(plugged: false)
            gf = 200; gw.didWake()
            gf = 205; gw.evaluate(plugged: true)
            require(gw.noticeCount == 0, "G10: スリープ復帰後 30 秒のあいだの抜き差しは言わない")
            gf = 240; gw.evaluate(plugged: false)
            require(gw.noticeCount == 1 && gw.lastNotice == "いってらっしゃい。", "G10: 30 秒を過ぎれば普通に言う（復帰中の変化は覚えていた）")

            // ===== G11・G4 ダウンロード：フォルダが開けないときは再試行・Unconfirmed の完了 =====
            let fm = FileManager.default
            let later = fm.temporaryDirectory.appendingPathComponent("deskpet-dl-later-\(UUID().uuidString)")
            let dl = DownloadWatch(app: self)
            dl.folderOverride = later; dl.tickSeconds = 0.3; dl.retryInterval = 0.5
            defaults.set(true, forKey: "downloadNotice")
            let t0 = Date(); dl.start()
            require(Date().timeIntervalSince(t0) < 0.1, "G11: 始めても main を止めない（フォルダは別のキューで開く）")
            wait(0.8)
            require(dl.running && !dl.watching, "G11: フォルダが開けないあいだは、見られていない")
            try! fm.createDirectory(at: later, withIntermediateDirectories: true)
            wait(1.6)
            require(dl.watching, "G11: あとで開けるようになったら、設定を入れ直さなくても見始める")
            let unconfirmed = later.appendingPathComponent("Unconfirmed 555.crdownload")
            try! Data(count: 200).write(to: unconfirmed); wait(0.8)
            require(dl.noticeCount == 0, "G4: Unconfirmed の途中は言わない")
            try! fm.moveItem(at: unconfirmed, to: later.appendingPathComponent("real-name.zip")); wait(1.0)
            require(dl.noticeCount == 1 && dl.lastNotice == "ダウンロードが終わりました：real-name.zip", "G4: Chrome の Unconfirmed が本名に変わったら、その名前で 1 回知らせる")
            dl.stop(); wait(0.2)
            require(!dl.running && !dl.watching, "G11: 止めたら見ない")
            try? fm.removeItem(at: later)
            defaults.set(false, forKey: "downloadNotice")

            print("OK live guard review", String(format: "%.1f 秒", Date().timeIntervalSince(started))); exit(0)
