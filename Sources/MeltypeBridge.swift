// Meltype for Mac × Sobapal 連携のランタイム本体（20 連携機能の中核コントローラ）。
// ・片方だけ起動・片方だけインストールでもエラーゼロ・負荷ゼロで単体動作へ自動フォールバック。
// ・ローカル分散通知（ネットワーク不使用・ポート不使用）＋ 0600/flock の安全なファイル連携のみ。
import AppKit
import Darwin

// MARK: - ネイティブ高速「クイック語句登録」小窓（osascript 代替、#10）

final class MeltypeQuickAddPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

final class MeltypeQuickAddController: NSObject, NSTextFieldDelegate {
    private var panel: MeltypeQuickAddPanel?
    private let wordField = NSTextField(string: "")
    private let readingField = NSTextField(string: "")
    private let domainPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let errorLabel = NSTextField(labelWithString: "")
    private var onSubmit: ((String, String, String) -> Void)?
    private var domainIDs: [String] = [""]

    func show(
        near petFrame: CGRect,
        word: String,
        reading: String,
        userDomains: [(id: String, name: String)],
        onSubmit: @escaping (String, String, String) -> Void
    ) {
        close()
        self.onSubmit = onSubmit

        let w: CGFloat = 340, h: CGFloat = 198
        let p = MeltypeQuickAddPanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        p.title = "Meltype に語句登録"
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.onCancel = { [weak self] in self?.close() }

        let content = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let lblWord = NSTextField(labelWithString: "単語")
        lblWord.font = .systemFont(ofSize: 12, weight: .medium)
        lblWord.frame = NSRect(x: 16, y: 158, width: 52, height: 18)

        wordField.stringValue = word
        wordField.placeholderString = "登録する単語（例: Sobapal）"
        wordField.frame = NSRect(x: 74, y: 154, width: w - 90, height: 24)
        wordField.delegate = self

        let lblReading = NSTextField(labelWithString: "読み")
        lblReading.font = .systemFont(ofSize: 12, weight: .medium)
        lblReading.frame = NSRect(x: 16, y: 122, width: 52, height: 18)

        readingField.stringValue = reading
        readingField.placeholderString = "ひらがな（例: そばぱる）"
        readingField.frame = NSRect(x: 74, y: 118, width: w - 90, height: 24)
        readingField.delegate = self

        let lblTarget = NSTextField(labelWithString: "登録先")
        lblTarget.font = .systemFont(ofSize: 12, weight: .medium)
        lblTarget.frame = NSRect(x: 16, y: 86, width: 52, height: 18)

        domainPopup.removeAllItems()
        domainIDs = [""]
        domainPopup.addItem(withTitle: "ユーザー辞書")
        for d in userDomains {
            domainIDs.append(d.id)
            domainPopup.addItem(withTitle: "専門用語集：\(d.name)")
        }
        domainPopup.frame = NSRect(x: 74, y: 82, width: w - 90, height: 26)

        errorLabel.stringValue = ""
        errorLabel.font = .systemFont(ofSize: 11)
        errorLabel.textColor = .systemRed
        errorLabel.frame = NSRect(x: 16, y: 50, width: w - 32, height: 24)
        errorLabel.lineBreakMode = .byTruncatingTail

        let cancelBtn = NSButton(title: "キャンセル", target: self, action: #selector(cancelClicked))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"
        cancelBtn.frame = NSRect(x: w - 186, y: 14, width: 88, height: 28)

        let saveBtn = NSButton(title: "登録", target: self, action: #selector(submitClicked))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"
        saveBtn.frame = NSRect(x: w - 92, y: 14, width: 76, height: 28)

        for v: NSView in [lblWord, wordField, lblReading, readingField, lblTarget, domainPopup, errorLabel, cancelBtn, saveBtn] {
            content.addSubview(v)
        }
        p.contentView = content

        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: petFrame.midX, y: petFrame.midY)) } ?? NSScreen.main
        var origin = CGPoint(x: petFrame.midX - w / 2, y: petFrame.maxY + 8)
        if let vis = screen?.visibleFrame {
            origin.x = min(max(origin.x, vis.minX + 8), vis.maxX - w - 8)
            origin.y = min(max(origin.y, vis.minY + 8), vis.maxY - h - 8)
        }
        p.setFrameOrigin(origin)
        panel = p

        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(word.isEmpty ? wordField : readingField)
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
        onSubmit = nil
    }

    @objc private func cancelClicked() {
        close()
    }

    @objc private func submitClicked() {
        let word = wordField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        let reading = MeltypeOCRTermsLogic.katakanaToHiragana(
            readingField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        ).precomposedStringWithCanonicalMapping

        if word.isEmpty {
            errorLabel.stringValue = "単語を入力してください。"
            return
        }
        if word.count > MeltypeKeepSyncLogic.maxWordLength || word.contains(where: { $0.isNewline || $0 == "\t" }) {
            errorLabel.stringValue = "単語は 1 行・100 文字以内にしてください。"
            return
        }
        if !MeltypeKeepSyncLogic.isValidHiraganaReading(reading) {
            errorLabel.stringValue = "読みはひらがな 2 文字以上で入力してください。"
            return
        }
        let idx = max(0, min(domainPopup.indexOfSelectedItem, domainIDs.count - 1))
        let targetDomain = domainIDs[idx]
        let cb = onSubmit
        close()
        cb?(word, reading, targetDomain)
    }
}

// MARK: - Meltype 連携コントローラ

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
    private(set) var pendingSuggestions: [(reading: String, word: String)] = []

    private var meltypeRunning = false
    private var lastEventAt: Date = .distantPast
    private var pingTimer: Timer?
    private var fileWatcher: DispatchSourceFileSystemObject?
    private var fileWatcherFD: Int32 = -1
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lastBypassActive = false
    private var lastBypassSentAt: Date = .distantPast
    private var lastRoutedDomains: [String] = []
    private var lastDomainSentAt: Date = .distantPast
    private var lastSuggestionPromptAt: Date = .distantPast
    private var lastRecommitBubbleAt: Date = .distantPast
    private var lastMacSample: MacSample?
    private var heavyJobActive = false
    private var pasteWaiters: [String: (work: DispatchWorkItem, done: () -> Void)] = [:]
    private var recentTextWaiters: [String: (work: DispatchWorkItem, done: ((text: String, source: String)?) -> Void)] = [:]
    private var replaceRecentWaiters: [String: (work: DispatchWorkItem, done: (Bool) -> Void)] = [:]
    private let quickAddController = MeltypeQuickAddController()
    private var ocrExtracting = false

    init(app: App) {
        self.app = app
        super.init()
        loadConfig()
    }

    deinit { stop() }

    // MARK: - 公開ステータス

    var isMeltypeInstalled: Bool { Self.meltypeAppURL != nil }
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
                self.pushDomainRoutingForFrontApp(force: true)
            },
            ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard let self,
                      let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == MeltypeBridgeProtocol.bundleID else { return }
                self.handleMeltypeTerminated()
            },
            ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                self?.pushDomainRoutingForFrontApp(force: false)
            },
        ]

        startFileWatcherIfPresent()
        readMeltypeStatusFiles()

        if meltypeRunning {
            startPingLoop()
            sendPing(requestHealth: true)
            pushDomainRoutingForFrontApp(force: true)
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
        quickAddController.close()
        for (_, w) in pasteWaiters { w.work.cancel() }
        pasteWaiters.removeAll()
        for (_, w) in recentTextWaiters { w.work.cancel() }
        recentTextWaiters.removeAll()
        for (_, w) in replaceRecentWaiters { w.work.cancel() }
        replaceRecentWaiters.removeAll()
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
            if !config.autoZenzaiSafeMode && lastBypassActive {
                lastBypassActive = false
                sendCommand("zenzai_resume")
            }
            if config.autoDomainRouting {
                pushDomainRoutingForFrontApp(force: true)
            } else if !lastRoutedDomains.isEmpty {
                lastRoutedDomains = []
                sendCommand("set_runtime_domains", fields: ["domains": [], "ttlSec": 0])
            }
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
            // 負荷バイパスと一時専門用語集の TTL を継続更新（相手が落ちても自動失効する安全設計）
            self.reevaluateLoadBypass(forceRefresh: true)
            if self.config.autoDomainRouting && !self.lastRoutedDomains.isEmpty,
               Date().timeIntervalSince(self.lastDomainSentAt) > 60 {
                self.pushDomainRoutingForFrontApp(force: true)
            }
        }
        t.tolerance = 2.0
        RunLoop.main.add(t, forMode: .common)
        pingTimer = t
    }

    func sendPing(requestHealth: Bool) {
        guard meltypeRunning else { return }
        var caps: [String] = ["caret", "mode", "rhythm"]
        if config.bubbleHints { caps.append("bubbleHints") }
        if config.nativeQuickAdd { caps.append("quickAdd") }
        var payload: [String: Any] = [
            "v": MeltypeBridgeProtocol.protocolVersion,
            "pid": Int(ProcessInfo.processInfo.processIdentifier),
            "bundleID": Bundle.main.bundleIdentifier ?? "jp.ryo.deskpet",
            "capabilities": caps,
        ]
        if requestHealth { payload["requestID"] = UUID().uuidString }
        postJSON(payload, to: MeltypeBridgeProtocol.pingNotification)
    }

    func sendCommand(_ action: String, fields: [String: Any] = [:]) {
        guard meltypeRunning || action == "open_dict" || action == "open_judge" else { return }
        var payload = fields
        payload["v"] = MeltypeBridgeProtocol.protocolVersion
        payload["action"] = action
        payload["pid"] = Int(ProcessInfo.processInfo.processIdentifier)
        postJSON(payload, to: MeltypeBridgeProtocol.commandNotification)
    }

    private func sendAck(_ requestID: String) {
        sendCommand("ack", fields: ["requestID": requestID])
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
        guard let str = note.userInfo?["json"] as? String,
              let data = str.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = json["kind"] as? String else { return }
        DispatchQueue.main.async { [weak self] in
            self?.handleEvent(kind: kind, json: json)
        }
    }

    private func handleEvent(kind: String, json: [String: Any]) {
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
            if let ver = json["version"] as? String, !ver.isEmpty { health.meltypeVersion = ver }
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

        case "recommit":
            guard config.recommitReaction, let app, !app.mo.concealed, !app.quiet.holding else { return }
            let now = Date()
            guard now.timeIntervalSince(lastRecommitBubbleAt) >= 4.0 else { return }
            lastRecommitBubbleAt = now
            app.scene?.squash(0.06)
            if !app.bubble.locked {
                app.bubble.say("日英を自動修正しました。", near: app.petFrame, hold: 2.8)
                app.bubbleActions.offer(.meltypeRecommit)
            }

        case "hint_meaning":
            guard config.bubbleHints, let reqID = json["requestID"] as? String,
                  let text = json["text"] as? String, !text.isEmpty,
                  let app, !app.mo.concealed, !app.quiet.holding, !app.bubble.locked else { return }
            sendAck(reqID)
            app.bubble.say("📖 " + Lines.clean(text, limit: 120), near: app.petFrame, hold: 8)

        case "hint_misspelling":
            guard config.bubbleHints, let reqID = json["requestID"] as? String,
                  let text = json["text"] as? String, !text.isEmpty,
                  let app, !app.mo.concealed, !app.quiet.holding, !app.bubble.locked else { return }
            sendAck(reqID)
            app.bubble.say(Lines.clean(text, limit: 120), near: app.petFrame, hold: 10)
            app.bubbleActions.offer(.meltypeMisspelling)

        case "hint_clear":
            if case .meltypeMisspelling = app?.bubbleActions.notice {
                app?.bubbleActions.hideButtons()
                app?.bubble.hide()
            }

        case "quick_add_request":
            guard config.nativeQuickAdd, let reqID = json["requestID"] as? String, let app else { return }
            sendAck(reqID)
            let word = (json["word"] as? String) ?? ""
            let reading = (json["reading"] as? String) ?? ""
            let domains: [(id: String, name: String)] = ((json["userDomains"] as? [[String: Any]]) ?? []).compactMap {
                guard let id = $0["id"] as? String, let name = $0["name"] as? String else { return nil }
                return (id, name)
            }
            quickAddController.show(near: app.petFrame, word: word, reading: reading, userDomains: domains) { [weak self] w, r, dom in
                self?.sendCommand("quick_add_submit", fields: ["word": w, "reading": r, "domainID": dom])
            }

        case "suggestions_ready":
            let rawItems = (json["items"] as? [[String: Any]]) ?? []
            pendingSuggestions = rawItems.compactMap {
                guard let r = $0["reading"] as? String, let w = $0["word"] as? String, !r.isEmpty, !w.isEmpty else { return nil }
                return (r, w)
            }
            health.suggestionsCount = pendingSuggestions.count
            maybeOfferPendingSuggestion()

        case "rhythm":
            let stateStr = (json["state"] as? String) ?? "idle"
            let commits = (json["commits"] as? Int) ?? 0
            let chars = (json["chars"] as? Int) ?? 0
            let phase = MeltypeFlowState.Phase(rawValue: stateStr) ?? .idle
            let justPaused = flowState.update(phase: phase, commits: commits, chars: chars, now: Date())
            if justPaused {
                maybeOfferPendingSuggestion()
                flushDeferredBreakIfNeeded()
            }

        case "update_offer":
            if let ver = json["version"] as? String, !ver.isEmpty {
                health.updateVersion = ver
                refreshMeltypeSessionDots()
            }

        case "health_reply":
            health.installed = isMeltypeInstalled
            health.running = true
            health.bridgeLive = true
            health.meltypeVersion = (json["version"] as? String) ?? health.meltypeVersion
            health.zenzaiEnabled = (json["zenzaiEnabled"] as? Bool) ?? false
            health.zenzaiSuspended = (json["zenzaiSuspended"] as? Bool) ?? false
            health.zenzaiBypassed = (json["zenzaiBypassed"] as? Bool) ?? false
            health.liveConversion = json["liveConversion"] as? Bool
            health.detectionLevel = json["detectionLevel"] as? String
            health.enabledDomains = (json["enabledDomains"] as? [String]) ?? []
            health.runtimeDomains = (json["runtimeDomains"] as? [String]) ?? []
            health.suggestionsCount = (json["suggestionsCount"] as? Int) ?? 0
            health.updateVersion = json["updateVersion"] as? String
            if let zTag = json["zenzaiState"] as? String {
                health.zenzaiStateText = Self.zenzaiTagLabel(zTag)
            }
            health.lastUpdated = Date()
            refreshMeltypeSessionDots()
            app?.studio.model.refresh()

        case "paste_ready":
            if let reqID = json["requestID"] as? String, let waiter = pasteWaiters.removeValue(forKey: reqID) {
                waiter.work.cancel()
                waiter.done()
            }

        case "recent_text_reply":
            if let reqID = json["requestID"] as? String, let waiter = recentTextWaiters.removeValue(forKey: reqID) {
                waiter.work.cancel()
                let text = (json["text"] as? String) ?? ""
                let source = (json["source"] as? String) ?? "none"
                waiter.done(text.isEmpty || source == "secure" || source == "none" ? nil : (text, source))
            }

        case "replace_recent_result":
            if let reqID = json["requestID"] as? String, let waiter = replaceRecentWaiters.removeValue(forKey: reqID) {
                waiter.work.cancel()
                waiter.done((json["ok"] as? Bool) ?? false)
            }

        case "command_result":
            let msg = (json["message"] as? String) ?? ""
            if !msg.isEmpty {
                app?.speak(msg, hold: 4)
            }
            if (json["action"] as? String) == "suggestion_decision", !pendingSuggestions.isEmpty {
                pendingSuggestions.removeFirst()
                health.suggestionsCount = pendingSuggestions.count
            }
            requestHealthRefresh()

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
        lastBypassActive = false
        lastRoutedDomains = []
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
            if meltypeRunning {
                sendCommand("prompt_update")
            } else {
                openMeltypeDictionary(tab: "settings")
            }
            return true
        default:
            return false
        }
    }

    // MARK: - 負荷連動 Zenzai 自動セーフモード & 離席復帰先読み（#4）

    func noteMacSample(_ sample: MacSample) {
        lastMacSample = sample
        reevaluateLoadBypass(forceRefresh: false)
    }

    func noteHeavyJobChanged(active: Bool) {
        guard active != heavyJobActive else { return }
        heavyJobActive = active
        reevaluateLoadBypass(forceRefresh: false)
    }

    func noteAwayWoke() {
        guard meltypeRunning, !lastBypassActive else { return }
        sendCommand("zenzai_warmup")
    }

    private func reevaluateLoadBypass(forceRefresh: Bool) {
        guard meltypeRunning, config.autoZenzaiSafeMode else { return }
        let d = MeltypeLoadPolicy.evaluate(
            memPressure: lastMacSample?.memPressure,
            memUsage: lastMacSample?.memUsage,
            cpu: lastMacSample?.cpu,
            battery: lastMacSample?.battery,
            onBattery: lastMacSample?.onBattery ?? false,
            heavyJobActive: heavyJobActive
        )
        let now = Date()
        if d.shouldBypass {
            if !lastBypassActive || (forceRefresh && now.timeIntervalSince(lastBypassSentAt) >= 40) {
                lastBypassActive = true
                lastBypassSentAt = now
                sendCommand("zenzai_bypass", fields: ["ttlSec": 90.0, "reason": d.reason ?? "高負荷"])
            }
        } else if lastBypassActive {
            lastBypassActive = false
            sendCommand("zenzai_resume")
        }
    }

    // MARK: - 前面アプリ連動 専門用語集ルーティング（#11）

    func pushDomainRoutingForFrontApp(force: Bool) {
        guard meltypeRunning, config.autoDomainRouting else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let bid = front?.processIdentifier == getpid() ? nil : front?.bundleIdentifier
        let domains = MeltypeDomainRouterLogic.domains(for: bid, rules: config.appDomains)
        if !force && domains == lastRoutedDomains { return }
        lastRoutedDomains = domains
        lastDomainSentAt = Date()
        health.runtimeDomains = domains
        sendCommand("set_runtime_domains", fields: ["domains": domains, "ttlSec": 120.0])
    }

    // MARK: - ペースト衝突ガード（#16）

    /// AI 差し替え / Keep すぐ貼り付けの直前に Meltype の未確定文字を安全確定し、誤学習を抑制する。
    /// Meltype 不在時は 0ms で即座に completion() を呼ぶ。
    func prepareForPaste(suppressSec: Double = 2.0, completion: @escaping () -> Void) {
        guard isLive else {
            completion()
            return
        }
        let reqID = UUID().uuidString
        let work = DispatchWorkItem { [weak self] in
            guard let self, let waiter = self.pasteWaiters.removeValue(forKey: reqID) else { return }
            waiter.done()
        }
        pasteWaiters[reqID] = (work, completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        sendCommand("prepare_paste", fields: ["requestID": reqID, "suppressSec": suppressSec])
    }

    // MARK: - 選択なし 1 振り AI 変換・差し替え（#17）

    func requestRecentText(completion: @escaping ((text: String, source: String)?) -> Void) {
        guard isLive, !secureActive else {
            completion(nil)
            return
        }
        let reqID = UUID().uuidString
        let work = DispatchWorkItem { [weak self] in
            guard let self, let waiter = self.recentTextWaiters.removeValue(forKey: reqID) else { return }
            waiter.done(nil)
        }
        recentTextWaiters[reqID] = (work, completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20, execute: work)
        sendCommand("request_recent_text", fields: ["requestID": reqID])
    }

    func replaceRecentText(original: String, replacement: String, source: String, completion: @escaping (Bool) -> Void) {
        guard isLive, !secureActive else {
            completion(false)
            return
        }
        let reqID = UUID().uuidString
        let work = DispatchWorkItem { [weak self] in
            guard let self, let waiter = self.replaceRecentWaiters.removeValue(forKey: reqID) else { return }
            waiter.done(false)
        }
        replaceRecentWaiters[reqID] = (work, completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        sendCommand("replace_recent_text", fields: [
            "requestID": reqID,
            "original": original,
            "replacement": replacement,
            "source": source,
        ])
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
        // 自作分野を有効化（config.json は Meltype 本体に任せる：実行時追加で汚さず即効）
        if meltypeRunning {
            sendCommand("toggle_domain", fields: ["domainID": MeltypeBridgeProtocol.keepSyncDomainID, "enabled": true])
        }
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
        if meltypeRunning {
            sendCommand("import_term_domain", fields: ["path": tmp.path])
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { try? FileManager.default.removeItem(at: tmp) }
        } else {
            // Meltype 未起動時でも自作専門用語集として直接配置（次回 Meltype 起動で即認識）
            let hex = String(format: "%08x", UInt32.random(in: 0x1000_0000...0xffff_fffe))
            let dir = Self.meltypeDataDir.appendingPathComponent("terms", isDirectory: true)
            let dst = dir.appendingPathComponent("terms-user-\(hex).txt")
            let ok = writeMeltypeLockedFile(directory: dir, target: dst, content: rendered)
            try? FileManager.default.removeItem(at: tmp)
            app.speak(ok ? "「\(title)」（\(pairs.count) 語）を保存しました。Meltype 辞書から確認できます。" : "用語集の保存に失敗しました。")
        }
    }

    // MARK: - 登録提案のアンビエント案内（#13）＆ 執筆フロー後の休憩（#19）

    private func maybeOfferPendingSuggestion() {
        guard config.ambientSuggestions,
              let app, !app.mo.concealed, !app.quiet.holding, !app.bubble.locked,
              !isWritingFlow,
              let first = pendingSuggestions.first else { return }
        let now = Date()
        guard now.timeIntervalSince(lastSuggestionPromptAt) >= 120 else { return }
        lastSuggestionPromptAt = now
        let text = "よく使う「\(first.word)」（\(first.reading)）、Meltype 辞書に登録しておく？"
        app.bubble.say(text, near: app.petFrame, hold: 12)
        app.bubbleActions.offer(.meltypeSuggestion(reading: first.reading, word: first.word))
    }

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

    func performClockAction(_ id: String) {
        guard let app else { return }
        switch id {
        case "meltype-dict":
            openMeltypeDictionary()

        case "meltype-quick-add":
            if meltypeRunning {
                sendCommand("quick_add")
            } else {
                app.speak("Meltype が起動していないため、語句登録を開けませんでした。")
            }

        case "meltype-reconvert":
            if meltypeRunning {
                sendCommand("reconvert")
            } else {
                app.speak("Meltype が動いているときだけ再変換できます。")
            }

        case "meltype-toggle-live":
            if meltypeRunning {
                sendCommand("toggle_live")
            } else {
                app.speak("Meltype が起動していません。")
            }

        case "meltype-toggle-zenzai":
            if meltypeRunning {
                sendCommand("toggle_zenzai")
            } else {
                app.speak("Meltype が起動していません。")
            }

        case "meltype-level-cycle":
            if meltypeRunning {
                sendCommand("cycle_detection_level")
            } else {
                app.speak("Meltype が起動していません。")
            }

        case "meltype-judge":
            captureWordForMeltype { [weak self] word in
                self?.openMeltypeDictionary(tab: "judge", word: word)
            }

        case "meltype-learn-en":
            captureWordForMeltype { [weak self] word in
                guard let self else { return }
                guard !word.isEmpty else { self.app?.speak("学習する単語を選択するかコピーしてください。"); return }
                guard self.meltypeRunning else { self.app?.speak("Meltype が起動していません。"); return }
                self.sendCommand("learn_language", fields: ["word": word, "english": true])
            }

        case "meltype-learn-jp":
            captureWordForMeltype { [weak self] word in
                guard let self else { return }
                guard !word.isEmpty else { self.app?.speak("学習する単語を選択するかコピーしてください。"); return }
                guard self.meltypeRunning else { self.app?.speak("Meltype が起動していません。"); return }
                self.sendCommand("learn_language", fields: ["word": word, "english": false])
            }

        case "meltype-domains":
            openMeltypeDictionary(tab: "term")

        default:
            break
        }
    }

    func performUndoRecommit() {
        guard meltypeRunning else { return }
        sendCommand("undo_recommit")
    }

    func performAcceptMisspelling() {
        guard meltypeRunning else { return }
        sendCommand("accept_misspelling")
    }

    func performSuggestionDecision(accept: Bool, reading: String, word: String) {
        guard meltypeRunning else { return }
        sendCommand("suggestion_decision", fields: [
            "decision": accept ? "accept" : "reject",
            "reading": reading,
            "word": word,
        ])
    }

    func performOpenSuggestions() {
        guard meltypeRunning else { return }
        sendCommand("open_suggestions")
    }

    /// 選択語（⌘C）または Meltype の直前語、それも無ければクリップボードの短い語を取得する。
    private func captureWordForMeltype(completion: @escaping (String) -> Void) {
        let pb = NSPasteboard.general
        let fallback = (pb.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let selfFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
        if ClockKeys.trusted, !selfFront, let chord = ClockKey.parse("cmd+c") {
            let before = pb.changeCount
            _ = ClockKeys.post(chord)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                if pb.changeCount != before,
                   let copied = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !copied.isEmpty {
                    completion(String(copied.prefix(80)))
                    return
                }
                self?.requestRecentText { recent in
                    if let t = recent?.text, !t.isEmpty {
                        completion(String(t.prefix(80)))
                    } else {
                        completion(String(fallback.prefix(80)))
                    }
                }
            }
        } else {
            requestRecentText { recent in
                if let t = recent?.text, !t.isEmpty {
                    completion(String(t.prefix(80)))
                } else {
                    completion(String(fallback.prefix(80)))
                }
            }
        }
    }

    // MARK: - メンテナンス・ヘルスチェック（#20）

    func requestHealthRefresh() {
        refreshInstallAndRunningState()
        readMeltypeStatusFiles()
        if meltypeRunning {
            sendPing(requestHealth: true)
            sendCommand("health_ping", fields: ["requestID": UUID().uuidString])
        } else {
            app?.studio.model.refresh()
        }
    }

    func openMeltypeDictionary(tab: String? = nil, word: String? = nil) {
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
        var args: [String] = []
        if let tab, !tab.isEmpty { args += ["--tab", tab] }
        if let word, !word.isEmpty { args += ["--word", word] }
        cfg.arguments = args
        NSWorkspace.shared.openApplication(at: dictApp, configuration: cfg) { [weak self] appObj, _ in
            DispatchQueue.main.async {
                appObj?.activate(options: [.activateAllWindows])
                if tab != nil || word != nil {
                    var payload: [String: Any] = [:]
                    if let tab { payload["tab"] = tab }
                    if let word { payload["word"] = word }
                    self?.postJSON(payload, to: MeltypeBridgeProtocol.dictionaryCommandNotification)
                }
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
        if meltypeRunning {
            sendCommand("check_update")
            app?.speak("Meltype の更新を確認しています…", hold: 4)
        } else {
            app?.speak("Meltype が起動していません。")
        }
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
        default: return tag
        }
    }
}
