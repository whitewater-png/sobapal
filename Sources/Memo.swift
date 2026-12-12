// メモを預ける：時間になったら吹き出しで知らせる（アプリが止まっていた分は「さっきのメモ」）
import AppKit

struct Memo: Codable, Equatable {
    var id: String
    var text: String
    var due: Date
}

// PURE-BEGIN 純粋な部分（テストはここだけを切り出して確かめる）
enum MemoLogic {
    static let maxCount = 100, textLimit = 80, lateSeconds: TimeInterval = 120

    /// 壊れた要素 1 つで全部を失わないよう、要素ごとに読む
    private struct Lossy: Decodable {
        let memo: Memo?
        init(from d: Decoder) throws { memo = try? Memo(from: d) }
    }

    static func decoder() -> JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
    static func encoder() -> JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }

    /// 保存データを読む。broken は「読めなかった部分がある」（保存すると元が消えるので、呼び出し側で退避する）
    static func decode(_ data: Data?) -> (memos: [Memo], broken: Bool) {
        guard let data else { return ([], false) }
        guard let list = try? decoder().decode([Lossy].self, from: data) else { return ([], true) }
        var broken = false
        var seen = Set<String>()
        var out: [Memo] = []
        for item in list {
            guard var m = item.memo else { broken = true; continue }
            m.text = Lines.clean(m.text, limit: textLimit)
            if m.text.isEmpty || m.id.isEmpty || !seen.insert(m.id).inserted { broken = true; continue }
            out.append(m)
        }
        return (Array(sorted(out).prefix(maxCount)), broken)
    }

    static func encode(_ memos: [Memo]) -> Data? { try? encoder().encode(memos) }

    /// 期限の古い順（同じなら id で安定させる）
    static func sorted(_ memos: [Memo]) -> [Memo] {
        memos.sorted { $0.due != $1.due ? $0.due < $1.due : $0.id < $1.id }
    }

    /// 期限を過ぎたメモのうち、いちばん古い 1 件
    static func nextDue(_ memos: [Memo], now: Date) -> Memo? {
        sorted(memos).first { $0.due <= now }
    }

    /// 期限から 2 分以上過ぎている（アプリが止まっていた間の分）
    static func isLate(_ m: Memo, now: Date) -> Bool { now.timeIntervalSince(m.due) >= lateSeconds }

    static func message(_ m: Memo, now: Date) -> String {
        (isLate(m, now: now) ? "さっきのメモです：" : "メモの時間です：") + m.text
    }

    static func canAdd(count: Int) -> Bool { count < maxCount }

    /// 期限は過去にしない（選んでいる間に時間が過ぎた分を直す）
    static func clampDue(_ due: Date, now: Date) -> Date { max(due, now.addingTimeInterval(5)) }

    static func menuTitle(_ m: Memo, locale: Locale = Locale(identifier: "ja_JP"), tz: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = locale; f.timeZone = tz; f.dateFormat = "M/d HH:mm"
        return f.string(from: m.due) + "  " + String(m.text.prefix(20))
    }

    static func submenuTitle(count: Int) -> String { "預かっているメモ（\(count)）" }
}
// PURE-END

final class MemoBox: NSObject {
    weak var app: App?
    private var timer: Timer?
    private var memos: [Memo] = []
    private var warnedRaw: Data?
    static let key = "memos"

    init(app: App) { self.app = app; super.init() }

    private func warn(_ s: String) { FileHandle.standardError.write(Data(("deskpet memo: " + s + "\n").utf8)) }

    // MARK: 保存
    /// 毎回読み直す（外から書き換えられても追従）。読めない部分があれば、元データを別のキーに退避して 1 行知らせる
    private func load() {
        let raw = app?.defaults.data(forKey: Self.key)
        let r = MemoLogic.decode(raw)
        memos = r.memos
        if r.broken, let raw, let d = app?.defaults, warnedRaw != raw {
            warnedRaw = raw                              // 10 秒ごとに同じ警告を出さない
            warn("保存データの一部が読めませんでした。元データは \(Self.key).broken に残します")
            if d.data(forKey: Self.key + ".broken") == nil { d.set(raw, forKey: Self.key + ".broken") }
        }
    }

    private func save() {
        guard let data = MemoLogic.encode(memos) else { warn("保存できませんでした"); return }
        app?.defaults.set(data, forKey: Self.key)
    }

    // MARK: 預ける
    func ask() {
        guard let app else { return }
        load()
        guard MemoLogic.canAdd(count: memos.count) else {
            app.speak("メモがいっぱいです。古いものを消してくださいね。")
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "メモを預ける"
        alert.informativeText = "時間になったら知らせます。"
        alert.addButton(withTitle: "預ける")
        alert.addButton(withTitle: "やめる")

        let field = NSTextField(frame: NSRect(x: 0, y: 34, width: 300, height: 24))
        field.placeholderString = "例：14 時の打ち合わせ"
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 300, height: 28))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        let now = Date()
        picker.minDate = now
        picker.dateValue = now.addingTimeInterval(30 * 60)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 62))
        box.addSubview(field); box.addSubview(picker)
        alert.accessoryView = box
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = Lines.clean(field.stringValue, limit: MemoLogic.textLimit)
        guard !text.isEmpty else { return }
        load()                                           // ダイアログの間に変わっていても追従
        guard MemoLogic.canAdd(count: memos.count) else { return }
        memos.append(Memo(id: UUID().uuidString, text: text, due: MemoLogic.clampDue(picker.dateValue, now: Date())))
        memos = MemoLogic.sorted(memos)
        save()
        app.speak(app.line("memo_ok", "預かりました。時間になったら知らせますね。"))
    }

    // MARK: 期限の確認
    func start() {
        timer?.invalidate()
        guard let app else { return }
        timer = app.every(10) { [weak self] in self?.tick() }
    }

    private func tick() {
        guard let app, !app.bubble.locked else { return }   // 前のメモを出している間は次を出さない
        load()
        let now = Date()
        guard let m = MemoLogic.nextDue(memos, now: now) else { return }   // 1 回に 1 件。残りは次の回
        memos.removeAll { $0.id == m.id }
        save()
        if !app.view.dragging { app.scene.play(.waving, loops: 3) }
        app.speak(MemoLogic.message(m, now: now), hold: 30, lock: true)
    }

    // MARK: メニュー
    func fillMenu(_ menu: NSMenu) {
        load()
        guard !memos.isEmpty else { return }
        let sub = NSMenu()
        for m in memos {
            let item = NSMenuItem(title: MemoLogic.menuTitle(m), action: #selector(confirmDelete(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = m.id
            sub.addItem(item)
        }
        let top = NSMenuItem(title: MemoLogic.submenuTitle(count: memos.count), action: nil, keyEquivalent: "")
        top.submenu = sub
        menu.addItem(top)
    }

    @objc private func confirmDelete(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        load()
        guard let m = memos.first(where: { $0.id == id }) else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "このメモを消しますか？"
        alert.informativeText = MemoLogic.menuTitle(m)
        alert.addButton(withTitle: "消す")
        alert.addButton(withTitle: "やめる")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        load()
        memos.removeAll { $0.id == id }
        save()
    }
}
