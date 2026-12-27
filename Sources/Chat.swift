import AppKit

// PURE-BEGIN 純粋な部分（テストはここだけを切り出して確かめる）
enum ChatLogic {
    static let systemPrompt = "あなたはデスクトップに住む小さなキャラクターです。日本語で、やさしく短く、吹き出しに収まる140文字以内で答えてください。考えた過程は書かないでください。"
    static let fallbackReply = "うまく言葉になりませんでした。"
    static func prompt(name:String,mood:Int) -> String { systemPrompt + persona(name:name,mood:mood) }
    static func persona(name: String, mood: Int) -> String {
        let n = CompanionLogic.petName(name), m = CompanionLogic.mood(mood)
        var t = ""
        if !n.isEmpty { t += " あなたの名前は「\(n)」です。" }
        if m != 0 { t += " 性格は\(CompanionLogic.moodNames[m])：\(CompanionLogic.moodStyle[m])" }
        return t
    }

    static func stripThink(_ s: String) -> String {
        if let r = s.range(of: "</think>", options: .backwards) { return String(s[r.upperBound...]) }
        if s.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<think>") { return "" }
        return s
    }

    /// 吹き出しに出す形へ：think を除き、改行は空白に、掃除して 140 文字まで
    static func tidy(_ raw: String) -> String {
        let flat = stripThink(raw).components(separatedBy: .newlines).joined(separator: " ")
        let t = Lines.clean(flat, limit: 140)
        return t.isEmpty ? fallbackReply : t
    }

    /// 表示秒数：文字数から 8〜20 秒
    static func hold(for text: String) -> TimeInterval { min(20, max(8, 4 + Double(text.count) * 0.2)) }

    enum ClipboardPromptMode: String, CaseIterable, Equatable {
        case summarize
        case translate
        case polish
        case polite

        var title: String {
            switch self {
            case .summarize: return "要約"
            case .translate: return "翻訳"
            case .polish: return "校正"
            case .polite: return "丁寧語"
            }
        }
    }

    static let clipboardLimit = 2000

    private static func sanitizeClipboardText(_ text: String) -> String? {
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
        let bounded = String(unified.prefix(clipboardLimit * 4))
        let filtered = bounded.filter { ch in
            ch.unicodeScalars.count <= 8 &&
            !ch.unicodeScalars.contains { u in
                let v = u.value
                let ok = v == 0x0A || v == 0x09 || v == 0x200D
                return !ok && CharacterSet.controlCharacters.contains(u)
            }
        }
        let trimmed = filtered.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let body = String(trimmed.prefix(clipboardLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }

    /// クリップボード文章を安全に整形して AI 依頼用プロンプトを生成する。空なら nil
    static func clipboardPrompt(mode: ClipboardPromptMode, text: String) -> String? {
        guard let body = sanitizeClipboardText(text) else { return nil }
        switch mode {
        case .summarize:
            return "次の文章を日本語で簡潔に要約してください：\n\(body)"
        case .translate:
            return "次の文章が英語なら自然な日本語に、日本語なら自然な英語に翻訳してください：\n\(body)"
        case .polish:
            return "次の文章の誤字脱字を直し、読みやすく自然に言い換えてください：\n\(body)"
        case .polite:
            return "次の文章をビジネス向けの丁寧な日本語に言い換えてください：\n\(body)"
        }
    }

    /// 選択テキスト差し替え用に、元の文意を保ちつつ変換結果の本文だけを 140 文字以内で返すプロンプトを生成する。空なら nil
    static func transformPrompt(mode: ClipboardPromptMode, text: String) -> String? {
        guard let body = sanitizeClipboardText(text) else { return nil }
        switch mode {
        case .summarize:
            return "次の文章の元の意味を保ったまま簡潔に要約し、前置きや説明は書かずに変換結果の本文だけを140文字以内で返してください：\n\(body)"
        case .translate:
            return "次の文章が英語なら自然な日本語に、日本語なら自然な英語に元の意味を保って翻訳し、前置きや説明は書かずに変換結果の本文だけを140文字以内で返してください：\n\(body)"
        case .polish:
            return "次の文章の元の意味を保ったまま誤字脱字を直し読みやすく整え、前置きや説明は書かずに変換結果の本文だけを140文字以内で返してください：\n\(body)"
        case .polite:
            return "次の文章の元の意味を保ったままビジネス向けの丁寧な日本語に言い換え、前置きや説明は書かずに変換結果の本文だけを140文字以内で返してください：\n\(body)"
        }
    }
}
// PURE-END

/// キー入力を受けられる小さな入力窓（Esc で閉じる）
final class ChatPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

final class Chat: NSObject {
    weak var app: App?
    private(set) var busy = false
    private var capturing = false
    private var panel: ChatPanel?
    private var input: ChatInputView?
    init(app: App) { self.app = app; super.init() }
    func settings() { app?.studio.show(page:.ai) }

    func open() {
        guard let app else { return }
        if busy { app.speak("いま考えています。少し待ってくださいね。"); return }
        NSApp.activate(ignoringOtherApps: true)
        if let p = panel, p.isVisible { p.makeKeyAndOrderFront(nil); p.makeFirstResponder(input?.text); return }

        let w: CGFloat = 360, h = ChatInputLogic.panelHeight(ChatInputLogic.minHeight)
        let p = ChatPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.level = .floating; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let v = ChatInputView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        let destination = app.studio.model.hub.active?.provider.title ?? "未設定"
        v.placeholder = destination + " に送る（Shift+Enter で改行）"
        v.onSubmit = { [weak self] t in self?.submit(t) }
        v.onCancel = { [weak self] in self?.close() }
        v.onResize = { [weak self, weak p] newH in if let p { self?.grow(p, to: newH) } }
        p.contentView = v
        p.onCancel = { [weak self] in self?.close() }
        NotificationCenter.default.addObserver(self, selector: #selector(lostKey), name: NSWindow.didResignKeyNotification, object: p)

        // キャラの頭の上。画面からはみ出さないよう収める
        let cf = app.petFrame
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: cf.midX, y: cf.midY)) } ?? NSScreen.main
        var origin = CGPoint(x: cf.midX - w / 2, y: cf.maxY + 6)
        if let v = screen?.visibleFrame {
            origin.x = min(max(origin.x, v.minX + 4), v.maxX - w - 4)
            origin.y = min(max(origin.y, v.minY + 4), v.maxY - h - 4)
        }
        p.setFrameOrigin(origin)
        panel = p; input = v
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(v.text)
    }

    @objc private func lostKey() { close() }

    private func close() {
        if let p = panel { NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: p); p.orderOut(nil) }
        panel = nil; input = nil
        NSApp.deactivate()
    }

    private func submit(_ text: String) {
        close()
        guard !text.isEmpty else { return }
        send(text)
    }

    /// 行数に合わせて窓を上へ伸ばす（下端は動かさない）。画面の上下からははみ出さない
    private func grow(_ p: ChatPanel, to h: CGFloat) {
        var f = p.frame; f.size.height = h
        // 窓と重なりが最大の画面で収める（別のディスプレイへ飛ばない）
        let area: (NSRect) -> CGFloat = { $0.isNull ? 0 : $0.width * $0.height }
        let screen = NSScreen.screens.filter { $0.frame.intersects(f) }.max { area($0.frame.intersection(f)) < area($1.frame.intersection(f)) }
        f.origin.y = ChatInputLogic.clampY(f.origin.y, height: h, visible: screen?.visibleFrame)
        p.setFrame(f, display: true)
    }

    // MARK: 送信
    /// ユーザーが明示的に呼んだときだけクリップボードを読み、AI に依頼する
    func askClipboard(mode: ChatLogic.ClipboardPromptMode = .summarize) {
        guard let app else { return }
        if busy || capturing { app.speak("いま考えています。少し待ってくださいね。"); return }
        let raw = NSPasteboard.general.string(forType: .string) ?? ""
        guard let prompt = ChatLogic.clipboardPrompt(mode: mode, text: raw) else {
            app.speak("クリップボードに文章がありません。")
            return
        }
        send(prompt)
    }

    /// 選択テキスト（アクセシビリティ許可時は ⌘C で取得、未許可時は現在のクリップボード）を AI 変換し、差し替え可能な吹き出しで返す
    func transformSelection(mode: ChatLogic.ClipboardPromptMode = .polish) {
        guard let app else { return }
        if busy || capturing { app.speak("いま考えています。少し待ってくださいね。"); return }
        guard !app.studio.model.hub.busy else { app.presentNotice("AI の処理中です。少し待ってください。"); return }
        let pb = NSPasteboard.general
        let fallback = pb.string(forType: .string) ?? ""
        let selfFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
        if ClockKeys.trusted, !selfFront, let chord = ClockKey.parse("cmd+c") {
            let beforeCount = pb.changeCount
            capturing = true
            _ = ClockKeys.post(chord)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self else { return }
                self.capturing = false
                if pb.changeCount != beforeCount,
                   let copied = pb.string(forType: .string), !copied.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.runTransform(mode: mode, raw: copied, recentTarget: nil)
                    return
                }
                // 選択が無い場合、Meltype 連携が稼働中なら直前に打った 1 文を対象にする（明示操作時のみ、#17）
                if let bridge = self.app?.meltypeBridge, bridge.isLive {
                    bridge.requestRecentText { [weak self] recent in
                        guard let self else { return }
                        if let recent, !recent.text.isEmpty {
                            self.runTransform(mode: mode, raw: recent.text, recentTarget: recent)
                        } else {
                            self.runTransform(mode: mode, raw: fallback, recentTarget: nil)
                        }
                    }
                } else {
                    self.runTransform(mode: mode, raw: fallback, recentTarget: nil)
                }
            }
        } else if app.meltypeBridge.isLive {
            capturing = true
            app.meltypeBridge.requestRecentText { [weak self] recent in
                guard let self else { return }
                self.capturing = false
                if let recent, !recent.text.isEmpty {
                    self.runTransform(mode: mode, raw: recent.text, recentTarget: recent)
                } else {
                    self.runTransform(mode: mode, raw: fallback, recentTarget: nil)
                }
            }
        } else {
            runTransform(mode: mode, raw: fallback, recentTarget: nil)
        }
    }

    private func runTransform(mode: ChatLogic.ClipboardPromptMode, raw: String, recentTarget: (text: String, source: String)?) {
        guard let app else { return }
        if busy { app.speak("いま考えています。少し待ってくださいね。"); return }
        guard let prompt = ChatLogic.transformPrompt(mode: mode, text: raw) else {
            app.speak("変換する文章を選択するか、コピーしてください。")
            return
        }
        send(prompt, isTransform: true, recentTarget: recentTarget)
    }

    private func send(_ text: String, isTransform: Bool = false, recentTarget: (text: String, source: String)? = nil) {
        guard let app, !busy else { return }
        let hub = app.studio.model.hub
        guard !hub.busy else { app.presentNotice("AI の処理中です。少し待ってください。"); return }
        busy = true; app.updateRest()
        if !app.mo.concealed && !app.quiet.holding { app.bubble.say("……",near:app.petFrame,hold:60) }
        let system = ChatLogic.prompt(name:app.defaults.string(forKey:"petName") ?? "",mood:app.defaults.integer(forKey:"petMood"))
        Task { @MainActor [weak self] in
            guard let self, let app = self.app else { return }
            defer { self.busy = false; app.updateRest() }
            do {
                let (reply, warning) = try await hub.respond(user:text,system:system)
                app.aiHistory.record(prompt: text, reply: reply)
                app.bond.add(.chat)                                    // 案 28：AI と話せた +2
                if !app.view.dragging { app.scene.play(.waving,loops:1) }
                // A conversation isn't an inbox notification. Avoid retaining it in menus.
                if !app.mo.concealed && !app.quiet.holding {
                    let message = [warning,reply].compactMap { $0 }.joined(separator:"\n")
                    app.bubble.say(message,near:app.petFrame,hold:ChatLogic.hold(for:message))
                    if isTransform {
                        if let recentTarget {
                            app.bubbleActions.offer(.aiTransformRecent(text: reply, original: recentTarget.text, source: recentTarget.source))
                        } else {
                            app.bubbleActions.offer(.aiTransform(text: reply))
                        }
                    } else {
                        app.bubbleActions.offer(.aiReply(text: reply))
                    }
                }
                if let warning { app.inbox.record(warning) }
            } catch {
                if !app.view.dragging { app.scene.play(.failed,loops:1) }
                let reason = (error as? AIError)?.errorDescription ?? "通信できませんでした。"
                app.presentNotice(reason + " 設定 → AI との会話をご確認ください。",hold:12)
            }
        }
    }
}
