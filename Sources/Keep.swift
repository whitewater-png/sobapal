// メモをキープする：時刻を持たない、プレーンテキストのメモを最大 7 個まで置いておく（通知はしない）
import AppKit

struct Keep: Codable, Equatable {
    var id: String
    var text: String
    var created: Date
}

// PURE-BEGIN 純粋な部分（テストはここだけを切り出して確かめる）
enum KeepLogic {
    static let maxCount = 7, textLimit = 500, titleLimit = 20
    static let scalarCap = textLimit * 8, maxTagRun = 8   // 見えない文字を詰めて保存量・描画を増やされない

    /// 壊れた要素 1 つで全部を失わないよう、要素ごとに読む
    private struct Lossy: Decodable {
        let keep: Keep?
        init(from d: Decoder) throws { keep = try? Keep(from: d) }
    }

    static func decoder() -> JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
    static func encoder() -> JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }

    /// 改行とタブは残し、そのほかの制御文字・書式文字（文字の向きを変える記号・ゼロ幅スペースなど）は除く。
    /// ZWJ・ZWNJ（絵文字や各国語の文字をつなぐ）と、国旗のタグ文字は残す。結合文字が 4 つを超えて続く分は捨てる。
    /// 前後の空白を除き、limit 字で切る。文字（書記素）ではなく scalar 単位で見るので、巻き込んで消すことがない
    static func clean(_ s: String, limit: Int = textLimit) -> String {
        let unified = s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
        var out = String.UnicodeScalarView()
        var marks = 0, tags = 0
        for u in unified.unicodeScalars {
            if out.count >= scalarCap { break }          // 1 文字に scalar を詰め込んで上限を迂回されない
            let v = u.value
            let isTag = (0xE0020...0xE007F).contains(v)
            let isJoiner = v == 0x200C || v == 0x200D || v == 0xFE0F   // つなぎ。結合文字の連続は途切れさせない
            let keep = v == 0x0A || v == 0x09 || isJoiner || isTag || !CharacterSet.controlCharacters.contains(u)
            guard keep else { continue }
            if isTag { tags += 1; if tags > maxTagRun { continue } } else { tags = 0 }   // 国旗のタグ列は 6 つほど
            let cat = u.properties.generalCategory
            if cat == .nonspacingMark || cat == .enclosingMark {
                marks += 1
                if marks > 4 { continue }
            } else if !isJoiner && !isTag { marks = 0 }
            out.append(u)
        }
        let cut = String(String(out).prefix(limit))
        return cut.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 保存データを読む。件数が多くても切り捨てない（切り捨てて保存すると消えるため）。broken は「読めなかった部分がある」
    static func decode(_ data: Data?) -> (keeps: [Keep], broken: Bool) {
        guard let data else { return ([], false) }
        guard let list = try? decoder().decode([Lossy].self, from: data) else { return ([], true) }
        var broken = false
        var seen = Set<String>()
        var out: [Keep] = []
        for item in list {
            guard var k = item.keep else { broken = true; continue }
            k.text = clean(k.text, limit: Int.max)        // 長文を黙って切らない（編集時に知らせる）
            if k.text.isEmpty || k.id.isEmpty || !seen.insert(k.id).inserted { broken = true; continue }
            out.append(k)
        }
        return (out, broken)                            // 保存順＝追加順（小数秒を落とす日付では並べ直さない）
    }

    static func encode(_ keeps: [Keep]) -> Data? { try? encoder().encode(keeps) }

    static func canAdd(count: Int) -> Bool { count < maxCount }

    /// 追加。いっぱい・空・id の重複なら nil（何も消さない）
    static func added(_ keeps: [Keep], text: String, id: String, now: Date) -> [Keep]? {
        let t = clean(text)
        guard canAdd(count: keeps.count), !t.isEmpty, !id.isEmpty, !keeps.contains(where: { $0.id == id }) else { return nil }
        return keeps + [Keep(id: id, text: t, created: now)]
    }

    /// 編集。id と作成時刻は変えない。空・存在しない id なら nil
    static func updated(_ keeps: [Keep], id: String, text: String) -> [Keep]? {
        let t = clean(text)
        guard !t.isEmpty, keeps.contains(where: { $0.id == id }) else { return nil }
        return keeps.map { $0.id == id ? Keep(id: $0.id, text: t, created: $0.created) : $0 }
    }

    static func removed(_ keeps: [Keep], id: String) -> [Keep] { keeps.filter { $0.id != id } }

    /// 文字数の上限を超えているか（切ると入力が黙って消えるので、保存前に知らせる）
    static func isTooLong(_ s: String) -> Bool { clean(s, limit: Int.max).count > textLimit }

    /// メニューの 1 行：最初の空でない行の先頭 20 字（切れたら …）
    static func menuTitle(_ k: Keep) -> String {
        let lines = k.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let first = lines.first ?? ""
        let more = first.count > titleLimit || lines.count > 1
        return String(first.prefix(titleLimit)) + (more ? "…" : "")
    }

    static func submenuTitle(count: Int) -> String { "キープ中のメモ（\(count)/\(maxCount)）" }

    /// 最新のキープ（保存順＝追加順なので末尾）
    static func latest(_ keeps: [Keep]) -> Keep? { keeps.last }

    enum AddValidation: Equatable {
        case ok(String)
        case empty
        case tooLong
        case full
    }

    /// 追加前の検証（空・長すぎ・件数上限）
    static func validateAdd(_ raw: String, existingCount: Int) -> AddValidation {
        let t = clean(raw, limit: Int.max)
        if t.isEmpty { return .empty }
        if t.count > textLimit { return .tooLong }
        if !canAdd(count: existingCount) { return .full }
        return .ok(t)
    }

    enum QuickPastePlan: Equatable {
        case paste
        case copyOnly
    }

    /// クイック貼り付けの実行方針（アクセシビリティ許可あり かつ Deskpet 自身が前面でないときだけ ⌘V を送る）
    static func quickPastePlan(trusted: Bool, selfIsFront: Bool) -> QuickPastePlan {
        (trusted && !selfIsFront) ? .paste : .copyOnly
    }

    static let fullMessage = "キープのメモがいっぱいです（\(maxCount)個）。どれか消してから足してくださいね。"
    static let emptyMessage = "空のメモは保存しません。"
    static let clipboardEmptyMessage = "クリップボードに文章がありません。"
    static let tooLongMessage = "\(textLimit)字を超えているためキープできません。"
    static let noKeepMessage = "キープ中のメモがありません。"
    static let copiedOnlyMessage = "コピーしました（⌘V で貼り付けられます）。"
}
// PURE-END

final class KeepBox: NSObject {
    weak var app: App?
    private var keeps: [Keep] = []
    private var warnedRaw: Data?
    static let key = "keeps"

    // テスト・確認用に差し替える口
    var readClipboard: () -> String? = { NSPasteboard.general.string(forType: .string) }
    var writeClipboard: (String) -> Void = { text in
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
    var trusted: () -> Bool = { ClockKeys.trusted }
    var selfIsFront: () -> Bool = { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }
    var sendPaste: () -> Bool = {
        guard let chord = ClockKey.parse("cmd+v") else { return false }
        return ClockKeys.post(chord)
    }
    var pasteDelay: TimeInterval = 0.08
    var schedulePaste: (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    var say: ((String) -> Void)?
    var defaultsProvider: (() -> UserDefaults?)?
    var now: () -> Date = { Date() }
    var onKeepsChanged: (([Keep]) -> Void)?
    var prepareForPaste: ((@escaping () -> Void) -> Void)?

    init(app: App? = nil) { self.app = app; super.init() }

    private var storage: UserDefaults? { defaultsProvider?() ?? app?.defaults }

    private func speak(_ text: String) {
        if let say { say(text); return }
        app?.speak(text)
    }

    private func warn(_ s: String) { FileHandle.standardError.write(Data(("deskpet keep: " + s + "\n").utf8)) }

    // MARK: 保存
    /// 毎回読み直す（外から書き換えられても追従）。読めない部分があれば、元データを別のキーに退避して 1 行知らせる
    private func load() {
        let raw = storage?.data(forKey: Self.key)
        let r = KeepLogic.decode(raw)
        keeps = r.keeps
        if r.broken, let raw, let d = storage, warnedRaw != raw {
            warnedRaw = raw
            warn("保存データの一部が読めませんでした。元データは \(Self.key).broken に残します")
            let saved = d.dictionaryRepresentation().filter { $0.key.hasPrefix(Self.key + ".broken") }
            if !saved.values.contains(where: { ($0 as? Data) == raw }) {   // 同じ内容は増やさない
                let k = saved.isEmpty ? Self.key + ".broken" : Self.key + ".broken.\(Int(Date().timeIntervalSince1970 * 1000))"
                d.set(raw, forKey: k)                    // 内容が違えば 2 回目以降も別のキーに残す
            }
        }
    }

    private func save() {
        guard let data = KeepLogic.encode(keeps) else { warn("保存できませんでした"); return }
        storage?.set(data, forKey: Self.key)
        onKeepsChanged?(keeps)
    }

    /// 現在のキープ一覧スナップショットを返す（Meltype 辞書同期用）
    func currentKeepsSnapshot() -> [Keep] {
        load()
        return keeps
    }

    // MARK: 入力（複数行・プレーンテキスト）
    private func makeEditor(text: String) -> (NSScrollView, NSTextView) {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 360, height: 150))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let tv = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        tv.minSize = NSSize(width: 0, height: scroll.contentSize.height)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = .width
        tv.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.isRichText = false                            // 装飾なし
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.font = .systemFont(ofSize: NSFont.systemFontSize)
        tv.string = text
        scroll.documentView = tv
        return (scroll, tv)
    }

    /// 入力ダイアログ。OK なら整えた文、やめるなら nil。長すぎるときは入力を残したまま開き直す
    private func prompt(title: String, button: String, initial: String) -> String? {
        var text = initial
        var note = ""
        while true {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = note.isEmpty
                ? "文字だけを保存します（最大\(KeepLogic.textLimit)字）。パスワードなどは入れないでください。"
                : note
            alert.addButton(withTitle: button)
            alert.addButton(withTitle: "やめる")
            let (scroll, tv) = makeEditor(text: text)
            alert.accessoryView = scroll
            alert.window.initialFirstResponder = tv
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            text = tv.string
            if KeepLogic.isTooLong(text) {
                note = "\(KeepLogic.textLimit)字を超えています。短くしてください。"
                continue
            }
            let t = KeepLogic.clean(text)
            if t.isEmpty { app?.speak("空のメモは保存しません。"); return nil }
            return t
        }
    }

    // MARK: 追加
    func ask() {
        guard let app else { return }
        load()
        guard KeepLogic.canAdd(count: keeps.count) else { app.speak(KeepLogic.fullMessage); return }
        guard let text = prompt(title: "メモをキープする", button: "キープ", initial: "") else { return }
        load()                                           // ダイアログの間に変わっていても追従
        guard let next = KeepLogic.added(keeps, text: text, id: UUID().uuidString, now: Date()) else {
            copy(text)                                   // 打った文を失わない
            app.speak(KeepLogic.fullMessage + "（入れようとした文はコピーしてあります）"); return
        }
        keeps = next
        save()
        app.speak(app.line("keep_ok", "キープしました。"))
    }

    /// クリップボードの文章をそのままキープに追加する
    @discardableResult
    func addFromClipboard() -> Bool {
        guard let raw = readClipboard(), !KeepLogic.clean(raw, limit: Int.max).isEmpty else {
            speak(KeepLogic.clipboardEmptyMessage)
            return false
        }
        return addText(raw, silent: false)
    }

    /// 任意の文章をキープに追加する（吹き出しの「キープ」ボタン等からも利用）
    @discardableResult
    func addText(_ text: String, silent: Bool = false) -> Bool {
        load()
        switch KeepLogic.validateAdd(text, existingCount: keeps.count) {
        case .empty:
            if !silent { speak(KeepLogic.emptyMessage) }
            return false
        case .tooLong:
            if !silent { speak(KeepLogic.tooLongMessage) }
            return false
        case .full:
            if !silent { speak(KeepLogic.fullMessage) }
            return false
        case .ok(let cleaned):
            guard let next = KeepLogic.added(keeps, text: cleaned, id: UUID().uuidString, now: now()) else {
                if !silent { speak(KeepLogic.fullMessage) }
                return false
            }
            keeps = next
            save()
            if !silent { speak(app?.line("keep_ok", "キープしました。") ?? "キープしました。") }
            return true
        }
    }

    /// 指定したキープをコピーし、条件がそろえば前面アプリへすぐ貼り付ける
    @discardableResult
    func quickPaste(id: String) -> Bool {
        load()
        guard let k = keeps.first(where: { $0.id == id }) else { return false }
        performQuickPaste(k)
        return true
    }

    /// 最新のキープをコピーし、条件がそろえば前面アプリへすぐ貼り付ける
    @discardableResult
    func quickPasteLatest() -> Bool {
        load()
        guard let k = KeepLogic.latest(keeps) else {
            speak(KeepLogic.noKeepMessage)
            return false
        }
        performQuickPaste(k)
        return true
    }

    private func performQuickPaste(_ k: Keep) {
        copy(k.text)
        // アクセシビリティ許可はクロックアクションでのみ求める方針。ここでは許可ダイアログを出さずコピーのみ案内する
        guard trusted() else {
            speak(KeepLogic.copiedOnlyMessage)
            return
        }
        schedulePaste(pasteDelay) { [weak self] in
            guard let self else { return }
            switch KeepLogic.quickPastePlan(trusted: self.trusted(), selfIsFront: self.selfIsFront()) {
            case .paste:
                if let prepare = self.prepareForPaste {
                    prepare { [weak self] in
                        guard let self else { return }
                        if !self.sendPaste() {
                            self.speak(KeepLogic.copiedOnlyMessage)
                        }
                    }
                } else if !self.sendPaste() {
                    self.speak(KeepLogic.copiedOnlyMessage)
                }
            case .copyOnly:
                self.speak(KeepLogic.copiedOnlyMessage)
            }
        }
    }

    /// 案 16：キャラに落とされた文字を 1 件足す（ダイアログなし。吹き出しには出さない）。足せたら .keep、断ったら理由
    func addDropped(_ raw: String) -> TextDropLogic.Outcome {
        load()
        let r = TextDropLogic.judge(raw, existing: keeps.count)
        guard case .keep(let t) = r else { return r }
        guard let next = KeepLogic.added(keeps, text: t, id: UUID().uuidString, now: now()) else { return .full }
        keeps = next
        save()
        return r
    }

    // MARK: メニュー
    func fillMenu(_ menu: NSMenu) {
        load()
        let sub = NSMenu()
        let clipItem = NSMenuItem(title: "クリップボードからキープ", action: #selector(addFromClipboardMenu), keyEquivalent: "")
        clipItem.target = self
        sub.addItem(clipItem)
        if !keeps.isEmpty {
            sub.addItem(.separator())
            for k in keeps {
                let item = NSMenuItem(title: KeepLogic.menuTitle(k), action: nil, keyEquivalent: "")
                let ops = NSMenu()
                ops.addItem(op("すぐ貼り付け", #selector(quickPasteMenu(_:)), k.id))
                ops.addItem(op("コピー", #selector(copyText(_:)), k.id))
                ops.addItem(op("見る…", #selector(view(_:)), k.id))
                ops.addItem(op("編集…", #selector(edit(_:)), k.id))
                ops.addItem(.separator())
                ops.addItem(op("消す…", #selector(confirmDelete(_:)), k.id))
                item.submenu = ops
                sub.addItem(item)
            }
        }
        let top = NSMenuItem(title: KeepLogic.submenuTitle(count: keeps.count), action: nil, keyEquivalent: "")
        top.submenu = sub
        menu.addItem(top)
    }

    private func op(_ title: String, _ sel: Selector, _ id: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        item.target = self; item.representedObject = id
        return item
    }

    private func find(_ sender: NSMenuItem) -> Keep? {
        guard let id = sender.representedObject as? String else { return nil }
        load()
        return keeps.first { $0.id == id }
    }

    private func copy(_ text: String) {
        writeClipboard(text)
    }

    @objc private func addFromClipboardMenu() {
        _ = addFromClipboard()
    }

    @objc private func quickPasteMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        _ = quickPaste(id: id)
    }

    @objc private func copyText(_ sender: NSMenuItem) {
        guard let k = find(sender) else { return }
        copy(k.text)
    }

    @objc private func view(_ sender: NSMenuItem) {
        guard let k = find(sender) else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "キープしたメモ"
        alert.addButton(withTitle: "閉じる")
        alert.addButton(withTitle: "コピー")
        alert.addButton(withTitle: "編集…")
        let (scroll, tv) = makeEditor(text: k.text)
        tv.isEditable = false                            // 見るだけ（選んでコピーはできる）
        alert.accessoryView = scroll
        switch alert.runModal() {
        case .alertSecondButtonReturn: copy(k.text)
        case .alertThirdButtonReturn: editNow(k)
        default: break
        }
    }

    @objc private func edit(_ sender: NSMenuItem) {
        guard let k = find(sender) else { return }
        editNow(k)
    }

    private func editNow(_ k: Keep) {
        guard let text = prompt(title: "メモを編集", button: "保存", initial: k.text) else { return }
        load()
        guard let next = KeepLogic.updated(keeps, id: k.id, text: text) else {
            copy(text)
            app?.speak("そのメモはもうありません。打った文はコピーしてあります。"); return
        }
        keeps = next
        save()
    }

    @objc private func confirmDelete(_ sender: NSMenuItem) {
        guard let k = find(sender) else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "このメモを消しますか？"
        alert.informativeText = KeepLogic.menuTitle(k) + "\n消すと元に戻せません。"
        alert.addButton(withTitle: "消す")
        alert.addButton(withTitle: "やめる")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        load()
        keeps = KeepLogic.removed(keeps, id: k.id)
        save()
    }
}
