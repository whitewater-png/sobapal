// Meltype for Mac × Sobapal 連携のランタイム本体。渡すもの・渡さないものは docs/MELTYPE_BRIDGE.md。
// ・片方だけ起動・片方だけインストールでもエラーゼロ・負荷ゼロで単体動作へ自動フォールバック。
// ・ローカル分散通知（ネットワーク不使用・ポート不使用）＋ 0600/flock の安全なファイル連携のみ。
import AppKit
import Darwin

final class MeltypeBridgeBox: NSObject {
    weak var app: App?

    static var configURL: URL { DeskpetPaths.support.appendingPathComponent("meltype_bridge.json") }
    static var meltypeDataDir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Meltype", isDirectory: true)
    }
    static var meltypeAppURL: URL? {
        let candidates = [
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Input Methods/Meltype.app", isDirectory: true),
            URL(fileURLWithPath: "/Library/Input Methods/Meltype.app", isDirectory: true),
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Info.plist").path) }
    }

    private(set) var config = MeltypeBridgeConfig()
    private(set) var health = MeltypeHealthSnapshot()
    private(set) var lastCaret: MeltypeCaretSnapshot?
    private(set) var lastTrueMode: MeltypeTrueMode?
    private(set) var secureActive = false
    private(set) var zenzaiInferring = false
    private(set) var composingActive = false
    private(set) var zenzaiFileState: MeltypeZenzaiFileState?
    private(set) var updateFileState: MeltypeUpdateFileState?
    private(set) var flowState = MeltypeFlowState()
    private(set) var meltypeSessionActive = false

    private var meltypeRunning = false
    private var lastEventAt: Date = .distantPast
    private var pingTimer: Timer?
    private var fileWatcher: DispatchSourceFileSystemObject?
    private var fileWatcherFD: Int32 = -1
    private var workspaceObservers: [NSObjectProtocol] = []
    private var ocrExtracting = false

    init(app: App) {
        self.app = app
        super.init()
        loadConfig()
    }

    deinit { stop() }

    // MARK: - 公開ステータス

    var isMeltypeInstalled: Bool { Self.meltypeAppURL != nil }
    var isMeltypeRunning: Bool { meltypeRunning }
    var isLive: Bool { meltypeRunning && Date().timeIntervalSince(lastEventAt) < 60 }
    var isWritingFlow: Bool { config.flowProtection && flowState.isFlowingNow }
    /// Zenzai 推論中・変換中に SpriteKit 描画を控えさせる協調ヒント（#3）
    var shouldYieldGPU: Bool {
        config.zenzaiGpuYield && isLive && (zenzaiInferring || (composingActive && (lastCaret?.zenzaiActive ?? false)))
    }
    /// 足元リング用の Zenzai モデル取得進捗（0.0〜1.0、取得中でなければ nil、#7）
    var downloadProgress: Double? { zenzaiFileState?.downloadFraction() }

    /// 鮮度内の IMK キャレットスナップショット（#1, #2）。無ければ nil → TypeFollow は AX へフォールバック。
    func freshCaretSnapshot(now: Double = ProcessInfo.processInfo.systemUptime) -> MeltypeCaretSnapshot? {
        guard !secureActive, let snap = lastCaret, snap.isFresh(now: now) else { return nil }
        return snap
    }

    // MARK: - 起動・終了

    func start() {
        stop()
        loadConfig()
        refreshInstallAndRunningState()

        let dc = DistributedNotificationCenter.default()
        dc.addObserver(
            self,
            selector: #selector(onMeltypeEvent(_:)),
            name: MeltypeBridgeProtocol.eventNotification,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

        let ws = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard let self,
                      let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == MeltypeBridgeProtocol.bundleID else { return }
                self.meltypeRunning = true
                self.health.running = true
                self.startPingLoop()
                self.sendPing(requestHealth: true)
                self.app?.meltypeLink.notifyBridgeLifecycle(running: true)
            },
            ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard let self,
                      let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == MeltypeBridgeProtocol.bundleID else { return }
                self.handleMeltypeTerminated()
            },
        ]

        startFileWatcherIfPresent()
        readMeltypeStatusFiles()

        if meltypeRunning {
            startPingLoop()
            sendPing(requestHealth: true)
        }
    }

    func stop() {
        pingTimer?.invalidate()
        pingTimer = nil
        stopFileWatcher()
        DistributedNotificationCenter.default().removeObserver(self)
        let ws = NSWorkspace.shared.notificationCenter
        for o in workspaceObservers { ws.removeObserver(o) }
        workspaceObservers.removeAll()
    }

    // MARK: - 設定読み書き

    func loadConfig() {
        let data = try? Data(contentsOf: Self.configURL)
        config = MeltypeBridgeConfig.decode(data)
    }

    func updateConfig(_ mutate: (inout MeltypeBridgeConfig) -> Void) {
        mutate(&config)
        if let data = config.encode() {
            try? FileManager.default.createDirectory(at: DeskpetPaths.support, withIntermediateDirectories: true)
            try? data.write(to: Self.configURL, options: .atomic)
        }
        if meltypeRunning {
            sendPing(requestHealth: false)
        }
        if config.keepDictionarySync, let app {
            syncKeeps(app.keeps.currentKeepsSnapshot())
        } else {
            removeKeepSyncFile()
        }
        app?.studio.model.refresh()
    }

    // MARK: - Ping / Command 送信

    private func startPingLoop() {
        guard pingTimer == nil else { return }
        let t = Timer(timeInterval: 20.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.refreshInstallAndRunningState()
            guard self.meltypeRunning else {
                self.handleMeltypeTerminated()
                return
            }
            self.sendPing(requestHealth: false)
        }
        t.tolerance = 2.0
        RunLoop.main.add(t, forMode: .common)
        pingTimer = t
    }

    func sendPing(requestHealth: Bool) {
        guard meltypeRunning else { return }
        var payload: [String: Any] = [
            "v": MeltypeBridgeProtocol.protocolVersion,
            "pid": Int(ProcessInfo.processInfo.processIdentifier),
            "bundleID": Bundle.main.bundleIdentifier ?? "jp.ryo.deskpet",
            "capabilities": MeltypeBridgePolicy.capabilities,
        ]
        if requestHealth { payload["requestID"] = UUID().uuidString }
        postJSON(payload, to: MeltypeBridgeProtocol.pingNotification)
    }

    /// 送ってよい命令 (MeltypeBridgePolicy) だけを送る。分散通知はほかのアプリも受け取れるので、文字は載せない。
    private func sendCommand(_ action: String) {
        guard meltypeRunning, MeltypeBridgePolicy.sentCommands.contains(action) else { return }
        var payload: [String: Any] = [:]
        payload["v"] = MeltypeBridgeProtocol.protocolVersion
        payload["action"] = action
        payload["pid"] = Int(ProcessInfo.processInfo.processIdentifier)
        postJSON(payload, to: MeltypeBridgeProtocol.commandNotification)
    }

    private func postJSON(_ payload: [String: Any], to name: Notification.Name) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let json = String(data: data, encoding: .utf8) else { return }
        DistributedNotificationCenter.default().postNotificationName(
            name,
            object: nil,
            userInfo: ["json": json],
            deliverImmediately: true
        )
    }

    // MARK: - Meltype からのイベント受信

    @objc private func onMeltypeEvent(_ note: Notification) {
        guard let str = note.userInfo?["json"] as? String, str.utf8.count <= 4096,
              let data = str.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = json["kind"] as? String else { return }
        DispatchQueue.main.async { [weak self] in
            self?.handleEvent(kind: kind, json: json)
        }
    }

    private func handleEvent(kind: String, json: [String: Any]) {
        // 受ける知らせは MeltypeBridgePolicy の一覧だけ
        guard MeltypeBridgePolicy.acceptedEvents.contains(kind) else { return }
        lastEventAt = Date()
        if !meltypeRunning && kind != "lifecycle" {
            meltypeRunning = true
            startPingLoop()
        }
        health.installed = isMeltypeInstalled
        health.running = meltypeRunning
        health.bridgeLive = isLive

        switch kind {
        case "lifecycle":
            let state = (json["state"] as? String) ?? ""
            if let ver = MeltypeBridgePolicy.version(json["version"]) { health.meltypeVersion = ver }
            if state == "terminate" {
                handleMeltypeTerminated()
            } else {
                meltypeRunning = true
                health.running = true
                health.bridgeLive = true
                startPingLoop()
                sendPing(requestHealth: true)
                app?.meltypeLink.notifyBridgeLifecycle(running: true)
            }

        case "secure":
            secureActive = (json["active"] as? Bool) ?? true
            lastCaret = nil
            composingActive = false
            zenzaiInferring = false

        case "session":
            secureActive = false
            let active = (json["active"] as? Bool) ?? false
            meltypeSessionActive = active
            if !active {
                composingActive = false
                zenzaiInferring = false
                app?.idle.setMeltypeYield(false)
            }
            app?.meltypeLink.notifyBridgeSession(active: active)

        case "mode":
            secureActive = false
            let mode = (json["effectiveMode"] as? String) ?? "jp"
            let zState = (json["zenzaiState"] as? String) ?? "off"
            let zBypass = (json["zenzaiBypassed"] as? Bool) ?? false
            let bid = json["bundleID"] as? String
            let trueMode = MeltypeTrueMode(effectiveMode: mode, zenzaiState: zState, zenzaiBypassed: zBypass, bundleID: bid)
            let changed = trueMode != lastTrueMode
            lastTrueMode = trueMode
            health.zenzaiBypassed = zBypass
            health.zenzaiSuspended = (zState == "suspended")
            if changed {
                app?.inputMode.showMeltypeTrueMode(trueMode.toBadge())
                refreshMeltypeSessionDots()
            }

        case "caret":
            secureActive = false
            let rect = Self.decodeRect(json["rect"] as? [Double])
            let obstacles = ((json["obstacles"] as? [[Double]]) ?? []).compactMap(Self.decodeRect)
            let typing = (json["typing"] as? Bool) ?? false
            let composing = (json["composing"] as? Bool) ?? false
            let zenzaiActive = (json["zenzaiActive"] as? Bool) ?? false
            let bid = json["bundleID"] as? String
            composingActive = composing
            lastCaret = MeltypeCaretSnapshot(
                rect: rect,
                obstacles: obstacles,
                typing: typing,
                composing: composing,
                zenzaiActive: zenzaiActive,
                bundleID: bid,
                receivedAt: ProcessInfo.processInfo.systemUptime
            )
            app?.idle.setMeltypeYield(shouldYieldGPU)
            if typing || composing {
                app?.typeFollow.notifyMeltypeCaret(lastCaret!)
            }

        case "zenzai_inferring":
            zenzaiInferring = (json["active"] as? Bool) ?? false
            app?.idle.setMeltypeYield(shouldYieldGPU)

        case "rhythm":
            let stateStr = (json["state"] as? String) ?? "idle"
            let commits = (json["commits"] as? Int) ?? 0
            let chars = (json["chars"] as? Int) ?? 0
            let phase = MeltypeFlowState.Phase(rawValue: stateStr) ?? .idle
            let justPaused = flowState.update(phase: phase, commits: commits, chars: chars, now: Date())
            if justPaused {
                flushDeferredBreakIfNeeded()
            }

        case "health_reply":
            health.installed = isMeltypeInstalled
            health.running = true
            health.bridgeLive = true
            health.meltypeVersion = MeltypeBridgePolicy.version(json["version"]) ?? health.meltypeVersion
            health.zenzaiEnabled = (json["zenzaiEnabled"] as? Bool) ?? false
            health.zenzaiSuspended = (json["zenzaiSuspended"] as? Bool) ?? false
            health.zenzaiBypassed = (json["zenzaiBypassed"] as? Bool) ?? false
            health.liveConversion = json["liveConversion"] as? Bool
            health.detectionLevel = MeltypeBridgePolicy.detectionLevel(json["detectionLevel"])
            if let zTag = json["zenzaiState"] as? String {
                health.zenzaiStateText = Self.zenzaiTagLabel(zTag)
            }
            health.lastUpdated = Date()
            refreshMeltypeSessionDots()
            app?.studio.model.refresh()

        default:
            break
        }
    }

    private func handleMeltypeTerminated() {
        meltypeRunning = false
        meltypeSessionActive = false
        composingActive = false
        zenzaiInferring = false
        secureActive = false
        lastCaret = nil
        lastTrueMode = nil
        flowState.phase = .idle
        pingTimer?.invalidate()
        pingTimer = nil
        health.running = false
        health.bridgeLive = false
        health.runtimeDomains = []
        app?.idle.setMeltypeYield(false)
        app?.meltypeLink.notifyBridgeLifecycle(running: false)
        app?.studio.model.refresh()
    }

    // MARK: - ファイル監視（zenzai.json / update.json、#7）

    private func startFileWatcherIfPresent() {
        stopFileWatcher()
        let dir = Self.meltypeDataDir
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        fileWatcherFD = fd
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .attrib], queue: .main)
        src.setEventHandler { [weak self] in
            self?.readMeltypeStatusFiles()
        }
        src.setCancelHandler { [weak self] in
            if let fd = self?.fileWatcherFD, fd >= 0 { close(fd) }
            self?.fileWatcherFD = -1
        }
        src.resume()
        fileWatcher = src
    }

    private func stopFileWatcher() {
        fileWatcher?.cancel()
        fileWatcher = nil
    }

    func readMeltypeStatusFiles() {
        let dir = Self.meltypeDataDir
        let prevZ = zenzaiFileState
        zenzaiFileState = MeltypeZenzaiFileState.decode(try? Data(contentsOf: dir.appendingPathComponent("zenzai.json")))
        updateFileState = MeltypeUpdateFileState.decode(try? Data(contentsOf: dir.appendingPathComponent("update.json")))

        if let z = zenzaiFileState {
            health.zenzaiStateText = z.summaryText
            health.zenzaiSuspended = (z.state == "slow" || z.state == "loadFailed")
            if prevZ?.state == "downloading" && z.state == "ready" {
                app?.scene?.play(.waving, loops: 1)
                app?.speak("Meltype の Zenzai モデルの準備ができました！", hold: 6)
            }
        }
        app?.refreshAmbientRing()
        refreshMeltypeSessionDots()
        app?.studio.model.refresh()
    }

    private func refreshMeltypeSessionDots() {
        guard let dots = app?.sessionDots else { return }
        // Zenzai のダウンロード・安全弁停止を頭上ドットへ反映
        if let z = zenzaiFileState, z.state == "downloading" {
            let pct = min(max(z.progress ?? 0, 0), 100)
            dots.record(session: "meltype-zenzai", kind: "work", text: "Zenzai取得 \(pct)%", appBundleID: MeltypeBridgeProtocol.dictionaryBundleID)
        } else if health.zenzaiSuspended || (zenzaiFileState?.isSuspendedOrFailed == true) {
            dots.record(session: "meltype-zenzai", kind: "failed", text: "Zenzai停止（再起動で復帰）", appBundleID: nil)
        } else {
            dots.record(session: "meltype-zenzai", kind: "idle", text: "", appBundleID: nil)
        }

        // Meltype 新バージョン通知を頭上ドットへ反映
        if let ver = health.updateVersion, !ver.isEmpty {
            dots.record(session: "meltype-update", kind: "waiting", text: "Meltype v\(ver) 更新あり", appBundleID: nil)
        } else {
            dots.record(session: "meltype-update", kind: "idle", text: "", appBundleID: nil)
        }
    }

    /// 頭上ドットの Meltype エントリがクリックされたときのアクション（#7）
    func handleSessionDotClick(sessionID: String) -> Bool {
        switch sessionID {
        case "meltype-zenzai":
            restartMeltypeToRecoverZenzai()
            return true
        case "meltype-update":
            checkMeltypeUpdateNow()
            return true
        default:
            return false
        }
    }

    // MARK: - Keep → Meltype 自作専門用語集 自動同期（#18）

    func syncKeeps(_ keeps: [Keep]) {
        guard config.keepDictionarySync, isMeltypeInstalled else { return }
        let entries = MeltypeKeepSyncLogic.entries(from: keeps)
        if entries.isEmpty {
            removeKeepSyncFile()
            return
        }
        let termsDir = Self.meltypeDataDir.appendingPathComponent("terms", isDirectory: true)
        let target = termsDir.appendingPathComponent(MeltypeBridgeProtocol.keepSyncFileName)
        let text = MeltypeKeepSyncLogic.renderTermFile(entries: entries)
        guard writeMeltypeLockedFile(directory: termsDir, target: target, content: text) else { return }
        // 初めて使うときは、利用者が Meltype 辞書の「専門用語集」で「Sobapal キープ」を ON にする
    }

    func removeKeepSyncFile() {
        let target = Self.meltypeDataDir
            .appendingPathComponent("terms", isDirectory: true)
            .appendingPathComponent(MeltypeBridgeProtocol.keepSyncFileName)
        try? FileManager.default.removeItem(at: target)
    }

    /// 0700 ディレクトリ・0600 ファイル・flock・原子的リネームで安全に書き込む。
    @discardableResult
    private func writeMeltypeLockedFile(directory: URL, target: URL, content: String) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let lockURL = directory.appendingPathComponent("." + target.lastPathComponent + ".lock")
            let lockFD = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
            guard lockFD >= 0 else { return false }
            defer { flock(lockFD, LOCK_UN); close(lockFD) }
            guard flock(lockFD, LOCK_EX) == 0 else { return false }

            let tmp = directory.appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString).tmp")
            guard let data = content.data(using: .utf8),
                  fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
            if rename(tmp.path, target.path) != 0 {
                try? fm.removeItem(at: tmp)
                return false
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: - OCR テキスト → AI 固有名詞抽出 → Meltype 専門用語集インポート（#12）

    func extractAndImportOCRTerms(from ocrText: String) {
        guard let app else { return }
        guard isMeltypeInstalled else {
            app.speak("Meltype for Mac が見つかりませんでした。")
            return
        }
        // 動いている Meltype へは取り込めない。AI に送る前に断る
        guard !meltypeRunning else {
            app.speak("いまは取り込めません。Meltype 辞書の「専門用語集」から登録してください。")
            return
        }
        guard !ocrExtracting else {
            app.speak("いま専門用語を抽出しています。少し待ってくださいね。")
            return
        }
        guard let prompt = MeltypeOCRTermsLogic.extractionPrompt(ocrText: ocrText) else {
            app.speak("抽出できる文字がありませんでした。")
            return
        }
        let hub = app.studio.model.hub
        guard !hub.busy else {
            app.speak("AI の処理中です。少し待ってください。")
            return
        }
        ocrExtracting = true
        app.speak("OCR 結果から専門用語を抽出しています…", hold: 30)
        Task { @MainActor [weak self] in
            guard let self, let app = self.app else { return }
            defer { self.ocrExtracting = false }
            do {
                let (reply, _) = try await hub.respond(
                    user: prompt,
                    system: "日本語入力辞書用の専門用語抽出アシスタントです。指定フォーマットのみを返してください。"
                )
                let pairs = MeltypeOCRTermsLogic.parsePairs(reply)
                guard !pairs.isEmpty else {
                    app.speak("辞書に登録できそうな専門用語が見つかりませんでした。")
                    return
                }
                self.confirmAndImportOCRTerms(pairs)
            } catch {
                app.speak("用語の抽出に失敗しました（AI 設定をご確認ください）。")
            }
        }
    }

    private func confirmAndImportOCRTerms(_ pairs: [(reading: String, word: String)]) {
        guard let app else { return }
        let df = DateFormatter()
        df.dateFormat = "MMdd-HHmm"
        let title = "OCR用語集 \(df.string(from: Date()))"
        let preview = pairs.prefix(15).map { "\($0.reading)  →  \($0.word)" }.joined(separator: "\n")
            + (pairs.count > 15 ? "\n…ほか \(pairs.count - 15) 語" : "")

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Meltype の自作専門用語集に取り込みますか？（\(pairs.count) 語）"
        alert.informativeText = preview
        alert.addButton(withTitle: "取り込む")
        alert.addButton(withTitle: "キャンセル")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let rendered = MeltypeOCRTermsLogic.renderDomainFile(title: title, pairs: pairs)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sobapal-ocr-terms-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: tmp.path, contents: Data(rendered.utf8), attributes: [.posixPermissions: 0o600]) else {
            app.speak("一時ファイルを作成できませんでした。")
            return
        }
        // Meltype 未起動時でも自作専門用語集として直接配置（次回 Meltype 起動で即認識）
        let hex = String(format: "%08x", UInt32.random(in: 0x1000_0000...0xffff_fffe))
        let dir = Self.meltypeDataDir.appendingPathComponent("terms", isDirectory: true)
        let dst = dir.appendingPathComponent("terms-user-\(hex).txt")
        let ok = writeMeltypeLockedFile(directory: dir, target: dst, content: rendered)
        try? FileManager.default.removeItem(at: tmp)
        app.speak(ok ? "「\(title)」（\(pairs.count) 語）を保存しました。Meltype 辞書から確認できます。" : "用語集の保存に失敗しました。")
    }

    // MARK: - 登録提案のアンビエント案内（#13）＆ 執筆フロー後の休憩（#19）

    func deferBreakCare(message: String) {
        flowState.deferredBreakMessage = message
    }

    private func flushDeferredBreakIfNeeded() {
        guard let msg = flowState.deferredBreakMessage, let app, !app.mo.concealed, !app.quiet.holding else { return }
        flowState.deferredBreakMessage = nil
        app.scene?.play(.waving, loops: 1)
        app.speak(msg, hold: 8)
    }

    // MARK: - 内蔵クロックアクション・メニューアクション（#8, #9, #10, #13, #14, #15, #20）

    /// Meltype への登録・学習・再変換・設定の変更は Meltype の側で行うので、案内だけを出す。
    func performClockAction(_ id: String) {
        switch id {
        case "meltype-dict", "meltype-judge", "meltype-domains":
            openMeltypeDictionary()
        default:
            app?.speak(MeltypeBridgePolicy.unavailableMessage)
        }
    }

    func performUndoRecommit() { app?.speak(MeltypeBridgePolicy.unavailableMessage) }
    func performAcceptMisspelling() { app?.speak(MeltypeBridgePolicy.unavailableMessage) }
    func performSuggestionDecision(accept: Bool, reading: String, word: String) { app?.speak(MeltypeBridgePolicy.unavailableMessage) }
    func performOpenSuggestions() { app?.speak(MeltypeBridgePolicy.unavailableMessage) }

    // MARK: - メンテナンス・ヘルスチェック（#20）

    func requestHealthRefresh() {
        refreshInstallAndRunningState()
        readMeltypeStatusFiles()
        if meltypeRunning {
            sendPing(requestHealth: true)
            sendCommand("health_ping")
        } else {
            app?.studio.model.refresh()
        }
    }

    /// Meltype 辞書を開く。語やタブは渡さない。
    func openMeltypeDictionary() {
        guard let meltypeApp = Self.meltypeAppURL else {
            app?.speak("Meltype for Mac が見つかりませんでした。")
            return
        }
        let dictApp = meltypeApp.appendingPathComponent("Contents/Helpers/MeltypeDictionary.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: dictApp.appendingPathComponent("Contents/Info.plist").path) else {
            app?.speak("Meltype 辞書アプリが見つかりませんでした。")
            return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        cfg.addsToRecentItems = false
        cfg.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: dictApp, configuration: cfg) { appObj, _ in
            DispatchQueue.main.async {
                appObj?.activate(options: [.activateAllWindows])
            }
        }
    }

    func openMeltypeDataFolder() {
        let dir = Self.meltypeDataDir
        if FileManager.default.fileExists(atPath: dir.path) {
            NSWorkspace.shared.open(dir)
        } else {
            app?.speak("Meltype のデータフォルダが見つかりませんでした。")
        }
    }

    /// Zenzai 安全弁停止時などに Meltype IME プロセスを穏やかに再起動する（macOS IMK が次の入力で自動再起動する）。
    func restartMeltypeToRecoverZenzai() {
        let running = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == MeltypeBridgeProtocol.bundleID }
        guard !running.isEmpty else {
            app?.speak("Meltype は現在停止しています。入力欄で打ち始めると起動します。")
            return
        }
        for proc in running { proc.terminate() }
        app?.speak("Meltype を再起動しました。次に文字を打つと Zenzai が復帰します。", hold: 6)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.requestHealthRefresh()
        }
    }

    func checkMeltypeUpdateNow() {
        app?.speak("Meltype の入力メニューの「今すぐ更新を確認する」を使ってください。")
    }

    // MARK: - 内部ヘルパー

    private func refreshInstallAndRunningState() {
        health.installed = isMeltypeInstalled
        if let url = Self.meltypeAppURL,
           let plist = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
           let ver = plist["CFBundleShortVersionString"] as? String {
            health.meltypeVersion = ver
        }
        meltypeRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == MeltypeBridgeProtocol.bundleID }
        health.running = meltypeRunning
        health.bridgeLive = isLive
    }

    private static func decodeRect(_ arr: [Double]?) -> CGRect? {
        guard let a = arr, a.count == 4, a.allSatisfy({ $0.isFinite }) else { return nil }
        return CGRect(x: a[0], y: a[1], width: a[2], height: a[3])
    }

    private static func zenzaiTagLabel(_ tag: String) -> String {
        switch tag {
        case "ready": return "準備完了（稼働中）"
        case "downloading": return "モデル取得中"
        case "bypass": return "高負荷バイパス中"
        case "suspended": return "安全弁により一時停止中"
        case "off": return "OFF"
        default: return "未確認"
        }
    }
}
