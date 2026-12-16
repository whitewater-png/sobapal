            // 案 8 を、実際の CLI（--run / --watch-pid / --watch-file）が送る合図で確かめる。
            // 確認用アプリ自身の実行ファイルを CLI として呼ぶ（合図の通り道は DESKPET_SIGNAL_NAME で確認用に分かれている）
            let started = Date()
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
            signals.start()                                   // 合図を受け始める（この確認用アプリの通り道だけ）
            awake.batteryProvider = { nil }
            let pid = ProcessInfo.processInfo.processIdentifier
            func assertions() -> String {
                let pr = Process(); pr.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); pr.arguments = ["-g", "assertions"]
                let pipe = Pipe(); pr.standardOutput = pipe
                do { try pr.run() } catch { return "" }
                let data = pipe.fileHandleForReading.readDataToEndOfFile(); pr.waitUntilExit()
                return String(decoding: data, as: UTF8.self)
            }
            func mine() -> Bool { assertions().split(separator: "\n").contains { $0.contains("pid \(pid)(") && $0.contains("PreventUserIdleSystemSleep") && $0.contains("named: \"\(AwakeBox.assertionName)\"") } }
            func spawn(_ exe: String, _ args: [String]) -> Process {
                let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
                p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
                try! p.run(); return p
            }
            let me = Bundle.main.executablePath!
            require(!awake.holding && !mine(), "guard8cli: 始めは持たない")
            // --signal work（セッション cli）は「自分で頼んだ見張り」ではない
            _ = spawn(me, ["--signal", "work", "テスト"]); wait(0.6)
            require(signals.hasWork && !awake.holding && !mine(), "guard8cli: --signal の作業中では持たない")
            _ = spawn(me, ["--signal", "idle"]); wait(0.4)
            // --watch-file（サイズが 3 回続けて変わらないと終わる＝約 6 秒）
            let tmpFile = NSTemporaryDirectory() + "deskpet-guard-watch-\(UUID().uuidString).txt"
            try! "abc".write(toFile: tmpFile, atomically: true, encoding: .utf8)
            let wf = spawn(me, ["--watch-file", tmpFile]); wait(0.8)
            require(signals.requestedWatchCount == 1 && awake.holding && mine(), "guard8cli: --watch-file の間は持つ（pmset に pid の行）")
            // --run
            let rn = spawn(me, ["--run", "--", "sleep", "1.5"]); wait(0.6)
            require(signals.requestedWatchCount == 2 && awake.holding, "guard8cli: --run が増えると 2 件")
            // --watch-pid
            let sl = spawn("/bin/sleep", ["3"])
            let wp = spawn(me, ["--watch-pid", "\(sl.processIdentifier)", "sleep"]); wait(0.6)
            require(signals.requestedWatchCount == 3 && awake.holding, "guard8cli: --watch-pid が増えると 3 件")
            // --run が終わる（約 1.5 秒）→ 2 件に戻る
            var waited = 0.0
            while rn.isRunning && waited < 5 { wait(0.2); waited += 0.2 }
            wait(0.4)
            require(signals.requestedWatchCount == 2 && awake.holding, "guard8cli: --run が終わると 2 件に減っても持ち続ける")
            // 全部終わるまで待つ（--watch-pid は sleep 3 の終わり、--watch-file は約 6 秒）
            waited = 0.0
            while (wf.isRunning || wp.isRunning) && waited < 9 { wait(0.3); waited += 0.3 }
            wait(0.5)
            require(!wf.isRunning && !wp.isRunning, "guard8cli: （前提）CLI が全部終わった")
            require(signals.requestedWatchCount == 0 && !awake.holding && !mine(), "guard8cli: 見張りが全部終わると放す（pmset の行も消える）")
            try? FileManager.default.removeItem(atPath: tmpFile)
            print("OK live guard cli", String(format: "%.1f 秒", Date().timeIntervalSince(started))); exit(0)
