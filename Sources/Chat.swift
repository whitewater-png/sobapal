// ローカル LLM（OpenAI 互換 API）と会話する。外に送るのは、設定した API の場所だけ
import AppKit

// PURE-BEGIN 純粋な部分（テストはここだけを切り出して確かめる）
enum ChatLogic {
    static let defaultBase = "http://127.0.0.1:1234/v1"
    static let systemPrompt = "あなたはデスクトップに住む小さなキャラクターです。日本語で、やさしい です・ます 調で、1〜2 文、60 文字くらいまでで答えてください。考えた過程は書かないでください。"
    static let maxTurns = 6, maxTokens = 1024
    /// Double の 0.7 は JSON で 0.69999999999999996 になるので、10 進数で持つ
    static let temperature = NSDecimalNumber(string: "0.7")
    static let fallbackReply = "うまく言葉になりませんでした。"

    /// API の場所を検証する。scheme が http/https で host があること。末尾の / は取る。不正なら nil
    static func validateBase(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        guard !t.isEmpty, t.count <= 300, !t.contains(where: { $0.isWhitespace || $0.isNewline }),
              let c = URLComponents(string: t),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else { return nil }
        return t
    }

    static func url(base: String, path: String) -> URL? { URL(string: base + path) }

    /// 履歴は (ユーザー, キャラ) の組。直近 maxTurns 往復だけ使う
    static func buildBody(model: String, history: [(String, String)], user: String, reasoning: Bool) -> Data? {
        var messages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for (u, a) in history.suffix(maxTurns) {
            messages.append(["role": "user", "content": u]); messages.append(["role": "assistant", "content": a])
        }
        messages.append(["role": "user", "content": user])
        var body: [String: Any] = ["model": model, "messages": messages, "temperature": temperature,
                                   "max_tokens": maxTokens, "stream": false]
        if reasoning { body["reasoning_effort"] = "none" }
        return try? JSONSerialization.data(withJSONObject: body)
    }

    /// GET /models の data[0].id
    static func firstModelID(_ data: Data) -> String? {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = o["data"] as? [Any], let first = list.first as? [String: Any],
              let id = first["id"] as? String else { return nil }
        let t = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// choices[0].message.content（形が違えば nil）
    static func rawContent(_ data: Data) -> String? {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let choices = o["choices"] as? [Any], let c = choices.first as? [String: Any],
              let m = c["message"] as? [String: Any], let content = m["content"] as? String else { return nil }
        return content
    }

    /// </think> があればその後ろだけ。<think> で始まって閉じていなければ空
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
}
// PURE-END

/// キー入力を受けられる小さな入力窓（Esc で閉じる）
final class ChatPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

final class Chat: NSObject, NSTextFieldDelegate {
    weak var app: App?
    private(set) var busy = false
    private var panel: ChatPanel?
    private var field: NSTextField?
    private var history: [(String, String)] = []
    private var cachedModel: (base: String, id: String)?
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 90; c.timeoutIntervalForResource = 90
        return URLSession(configuration: c)
    }()

    init(app: App) { self.app = app; super.init() }

    private var base: String {
        ChatLogic.validateBase(app?.defaults.string(forKey: "chatBase") ?? "") ?? ChatLogic.defaultBase
    }
    private var modelSetting: String {
        Lines.clean(app?.defaults.string(forKey: "chatModel") ?? "", limit: 200)
    }
    private func warn(_ s: String) { FileHandle.standardError.write(Data(("deskpet chat: " + s + "\n").utf8)) }

    // MARK: 設定
    func settings() {
        guard let app else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "会話の設定"
        alert.informativeText = "OpenAI 互換の API（LM Studio など）の場所を入れてください。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "やめる")
        func row(_ y: CGFloat, _ label: String, _ value: String) -> (NSTextField, NSTextField) {
            let l = NSTextField(labelWithString: label); l.frame = NSRect(x: 0, y: y + 24, width: 340, height: 16)
            l.font = .systemFont(ofSize: 11)
            let f = NSTextField(frame: NSRect(x: 0, y: y, width: 340, height: 22)); f.stringValue = value
            return (l, f)
        }
        let (l1, f1) = row(48, "API の場所（…/v1）", app.defaults.string(forKey: "chatBase") ?? ChatLogic.defaultBase)
        let (l2, f2) = row(0, "モデル名（空なら最初のモデル）", app.defaults.string(forKey: "chatModel") ?? "")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 92))
        [l1, f1, l2, f2].forEach { box.addSubview($0) }
        alert.accessoryView = box
        alert.window.initialFirstResponder = f1
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let ok = ChatLogic.validateBase(f1.stringValue) else {
            let e = NSAlert()
            e.messageText = "API の場所が正しくありません"
            e.informativeText = "http:// か https:// で始まる場所を入れてください（例：http://127.0.0.1:1234/v1）。保存していません。"
            e.runModal()
            return
        }
        app.defaults.set(ok, forKey: "chatBase")
        app.defaults.set(Lines.clean(f2.stringValue, limit: 200), forKey: "chatModel")
        cachedModel = nil                                // 設定を変えたら覚えたモデル名は忘れる
        history.removeAll()
    }

    // MARK: 入力窓
    func open() {
        guard let app else { return }
        if busy { app.speak("いま考えています。少し待ってくださいね。"); return }
        NSApp.activate(ignoringOtherApps: true)
        if let p = panel, p.isVisible { p.makeKeyAndOrderFront(nil); p.makeFirstResponder(field); return }

        let w: CGFloat = 280, h: CGFloat = 40
        let p = ChatPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.level = .floating; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        bg.material = .popover; bg.state = .active; bg.wantsLayer = true
        bg.layer?.cornerRadius = 12; bg.layer?.masksToBounds = true
        let f = NSTextField(frame: NSRect(x: 10, y: 8, width: w - 20, height: 24))
        f.placeholderString = "話しかける（Enter で送る）"
        f.delegate = self; f.target = self; f.action = #selector(submit)
        bg.addSubview(f)
        p.contentView = bg
        p.onCancel = { [weak self] in self?.close() }
        NotificationCenter.default.addObserver(self, selector: #selector(lostKey), name: NSWindow.didResignKeyNotification, object: p)

        // キャラの頭の上。画面からはみ出さないよう収める
        let cf = app.panel.frame
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: cf.midX, y: cf.midY)) } ?? NSScreen.main
        var origin = CGPoint(x: cf.midX - w / 2, y: cf.maxY + 6)
        if let v = screen?.visibleFrame {
            origin.x = min(max(origin.x, v.minX + 4), v.maxX - w - 4)
            origin.y = min(max(origin.y, v.minY + 4), v.maxY - h - 4)
        }
        p.setFrameOrigin(origin)
        panel = p; field = f
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(f)
    }

    @objc private func lostKey() { close() }

    private func close() {
        if let p = panel { NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: p); p.orderOut(nil) }
        panel = nil; field = nil
        NSApp.deactivate()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { close(); return true }
        return false
    }

    @objc private func submit() {
        let text = Lines.clean(field?.stringValue ?? "", limit: 400)
        close()
        guard !text.isEmpty else { return }
        send(text)
    }

    // MARK: 送信
    func send(_ text: String) {
        guard let app, !busy else { return }
        busy = true
        app.updateRest()
        app.speak("……", hold: 60)
        let base = self.base
        let setting = modelSetting
        if !setting.isEmpty { post(base: base, model: setting, text: text, reasoning: true); return }
        if let c = cachedModel, c.base == base { post(base: base, model: c.id, text: text, reasoning: true); return }
        guard let url = ChatLogic.url(base: base, path: "/models") else { fail("URL を作れません"); return }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        session.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self else { return }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard err == nil, (200..<300).contains(code), let data, let id = ChatLogic.firstModelID(data) else {
                    self.fail("モデル一覧を取れません（\(err?.localizedDescription ?? "HTTP \(code)")）"); return
                }
                self.cachedModel = (base, id)
                self.post(base: base, model: id, text: text, reasoning: true)
            }
        }.resume()
    }

    private func post(base: String, model: String, text: String, reasoning: Bool) {
        guard let url = ChatLogic.url(base: base, path: "/chat/completions"),
              let body = ChatLogic.buildBody(model: model, history: history, user: text, reasoning: reasoning) else {
            fail("リクエストを作れません"); return
        }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        session.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self else { return }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 400, reasoning {                       // reasoning_effort を知らない相手：外して 1 回だけ再送
                    self.post(base: base, model: model, text: text, reasoning: false); return
                }
                guard err == nil, (200..<300).contains(code), let data, let raw = ChatLogic.rawContent(data) else {
                    self.fail("返事を取れません（\(err?.localizedDescription ?? "HTTP \(code)")）"); return
                }
                self.succeed(user: text, raw: raw)
            }
        }.resume()
    }

    private func succeed(user: String, raw: String) {
        guard let app else { busy = false; return }
        let reply = ChatLogic.tidy(raw)
        busy = false
        app.updateRest()
        if !app.view.dragging { app.scene.play(.waving, loops: 1) }
        app.speak(reply, hold: ChatLogic.hold(for: reply))
        history.append((user, reply))
        if history.count > ChatLogic.maxTurns { history.removeFirst(history.count - ChatLogic.maxTurns) }
    }

    private func fail(_ detail: String) {
        warn(detail)
        busy = false
        guard let app else { return }
        app.updateRest()
        if !app.view.dragging { app.scene.play(.failed, loops: 1) }
        app.speak(app.line("chat_error", "つながりませんでした。右クリックの「会話の設定」を確かめてください。"))
    }
}
