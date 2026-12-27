// メモを預ける：時間になったら吹き出しで知らせる（アプリが止まっていた分は「さっきのメモ」）
import AppKit

struct Memo: Codable, Equatable {
    var id: String
    var text: String
    var due: Date
    /// 知らせた時刻（nil＝まだ）。知らせたあとも完了するまで残し、再通知・日時変更ができる
    var fired: Date? = nil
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
        return (sorted(out), broken)
    }

    static func encode(_ memos: [Memo]) -> Data? { try? encoder().encode(memos) }

    /// 期限の古い順（同じなら id で安定させる）
    static func sorted(_ memos: [Memo]) -> [Memo] {
        memos.sorted { $0.due != $1.due ? $0.due < $1.due : $0.id < $1.id }
    }

    /// 期限を過ぎたメモのうち、いちばん古い 1 件
    static func nextDue(_ memos: [Memo], now: Date) -> Memo? {
        sorted(memos).first { $0.fired == nil && $0.due <= now }
    }

    /// 時間ボタン（秒）。知らせ済み・期限切れは「いまから」、まだ先のメモは「いまの期限から」ずらす
    static let presets: [(title: String, seconds: TimeInterval)] =
        [("5 分後", 300), ("10 分後", 600), ("30 分後", 1800), ("1 時間後", 3600), ("3 時間後", 10800), ("1 日後", 86400)]

    static func postponed(_ m: Memo, by seconds: TimeInterval, now: Date) -> Memo {
        var x = m
        let base = (m.fired != nil || m.due <= now) ? now : m.due
        x.due = base.addingTimeInterval(seconds); x.fired = nil
        return x
    }

    /// 日時を直接変える（過去は選べない）
    static func rescheduled(_ m: Memo, to due: Date, now: Date) -> Memo {
        var x = m; x.due = clampDue(due, now: now); x.fired = nil; return x
    }

    static func markFired(_ m: Memo, now: Date) -> Memo { var x = m; x.fired = now; return x }

    /// 完了＝その 1 件を消す
    static func completed(_ memos: [Memo], id: String) -> [Memo] { memos.filter { $0.id != id } }

    static func replacing(_ memos: [Memo], with m: Memo) -> [Memo] {
        sorted(memos.map { $0.id == m.id ? m : $0 })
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
        return (m.fired != nil ? "✓ " : "") + f.string(from: m.due) + "  " + String(m.text.prefix(20))
    }

    static func submenuTitle(count: Int) -> String { "預かっているメモ（\(count)）" }
}
// PURE-END

final class MemoBox: NSObject {
    @objc private func quickDate(_ sender:NSButton) {
        guard let picker = sender.superview?.subviews.compactMap({ $0 as? NSDatePicker }).first else { return }
        let now = Date()
        if sender.tag == 0, let tomorrow = Calendar.current.date(byAdding:.day,value:1,to:now), let morning = Calendar.current.date(bySettingHour:9,minute:0,second:0,of:tomorrow) { picker.dateValue = morning }
        else { picker.dateValue = now.addingTimeInterval(Double(sender.tag)) }
    }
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
        guard MemoLogic.canAdd(count: memos.filter { $0.fired == nil }.count) else {
            app.speak("通知待ちが100件です。完了したメモを整理してくださいね。")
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
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 96))
        field.frame = NSRect(x:0,y:70,width:320,height:24)
        picker.frame = NSRect(x:0,y:36,width:320,height:28)
        for (i,p) in [("5分",300),("10分",600),("30分",1800),("1時間",3600),("明朝9時",0)].enumerated() {
            let button = NSButton(title:p.0,target:self,action:#selector(quickDate(_:)))
            button.frame = NSRect(x:i*61,y:1,width:i == 4 ? 76 : 61,height:28); button.tag = p.1; button.bezelStyle = .rounded; button.controlSize = .small
            box.addSubview(button)
        }
        box.addSubview(field); box.addSubview(picker)
        alert.accessoryView = box
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = Lines.clean(field.stringValue, limit: MemoLogic.textLimit)
        guard !text.isEmpty else { return }
        load()                                           // ダイアログの間に変わっていても追従
        guard MemoLogic.canAdd(count: memos.filter { $0.fired == nil }.count) else { return }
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

    func tick() {   // 確認用に外からも呼べる（10 秒おきに自分でも呼ぶ）
        guard let app else { return }
        load()
        let now = Date()
        app.refreshAmbientRing()
        guard !app.bubble.locked else { return }   // 前のメモを出している間は次を出さない
        guard let m = MemoLogic.nextDue(memos, now: now) else { return }   // 1 回に 1 件。残りは次の回
        memos = MemoLogic.replacing(memos, with: MemoLogic.markFired(m, now: now))   // 完了までは残す
        save()
        if !app.view.dragging { app.scene.play(.waving, loops: 3) }
        app.speak(MemoLogic.message(m, now: now), hold: 30, lock: true)
        app.bubbleActions.offer(.memo(id: m.id))         // 案 15：吹き出しの下に「5 分後」「済んだ」
    }

    /// 次の未通知メモまでの残り秒数（無ければ nil）。足元のアンビエントリング用
    func nextDueRemaining(now: Date = Date()) -> TimeInterval? {
        guard let m = memos.first(where: { $0.fired == nil && $0.due > now }) else { return nil }
        return m.due.timeIntervalSince(now)
    }

    // MARK: メニュー
    func fillMenu(_ menu: NSMenu) {
        load()
        guard !memos.isEmpty else { return }
        let sub = NSMenu()
        for m in memos {
            let item = NSMenuItem(title: MemoLogic.menuTitle(m), action: nil, keyEquivalent: "")
            let ops = NSMenu()
            for (i, p) in MemoLogic.presets.enumerated() {
                let t = m.fired != nil || m.due <= Date() ? "\(p.title)に再通知" : "\(p.title)ずらす"
                ops.addItem(op(t, #selector(postpone(_:)), m.id, i))
            }
            ops.addItem(.separator())
            ops.addItem(op("日時を変更…", #selector(reschedule(_:)), m.id, 0))
            ops.addItem(op("完了", #selector(complete(_:)), m.id, 0))
            ops.addItem(op("消す…", #selector(confirmDelete(_:)), m.id, 0))
            item.submenu = ops
            sub.addItem(item)
        }
        let top = NSMenuItem(title: MemoLogic.submenuTitle(count: memos.count), action: nil, keyEquivalent: "")
        top.submenu = sub
        menu.addItem(top)
    }

    private func op(_ title: String, _ sel: Selector, _ id: String, _ index: Int) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        item.target = self; item.representedObject = id; item.tag = index
        return item
    }

    private func update(_ id: String, _ f: (Memo) -> Memo) {
        load()
        guard let m = memos.first(where: { $0.id == id }) else { return }
        memos = MemoLogic.replacing(memos, with: f(m))
        save()
    }

    @objc private func postpone(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, MemoLogic.presets.indices.contains(sender.tag) else { return }
        postpone(id: id, seconds: MemoLogic.presets[sender.tag].seconds)
    }

    /// 再通知・ずらし（メニューと吹き出しのボタンの共通の処理）。そのメモがあれば true
    @discardableResult
    func postpone(id: String, seconds: TimeInterval) -> Bool {
        load()
        guard memos.contains(where: { $0.id == id }) else { return false }
        update(id) { MemoLogic.postponed($0, by: seconds, now: Date()) }
        return true
    }

    @objc private func complete(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        complete(id: id)
    }

    /// 完了（メニューと吹き出しのボタンの共通の処理）。そのメモがあれば true
    @discardableResult
    func complete(id: String) -> Bool {
        load()
        let had = memos.contains { $0.id == id }
        memos = MemoLogic.completed(memos, id: id); save()
        return had
    }

    /// 予定の「5 分後にもう一度」：新しいメモを 1 件作る。知らせ待ちが上限なら作らず false
    @discardableResult
    func addFollowUp(text: String, after: TimeInterval) -> Bool {
        load()
        guard BubbleActionLogic.canCreateFollowUp(pendingCount: memos.filter { $0.fired == nil }.count) else { return false }
        memos.append(Memo(id: UUID().uuidString, text: text, due: Date().addingTimeInterval(after)))
        memos = MemoLogic.sorted(memos); save()
        return true
    }

    @objc private func reschedule(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        load()
        guard let m = memos.first(where: { $0.id == id }) else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "日時を変更"
        alert.informativeText = m.text
        alert.addButton(withTitle: "変更する")
        alert.addButton(withTitle: "やめる")
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 300, height: 28))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        let now = Date()
        picker.minDate = now
        picker.dateValue = max(m.due, now.addingTimeInterval(600))
        alert.accessoryView = picker
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let due = picker.dateValue
        update(id) { MemoLogic.rescheduled($0, to: due, now: Date()) }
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
        memos = MemoLogic.completed(memos, id: id)
        save()
    }
}