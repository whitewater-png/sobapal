// 通知履歴：吹き出しで話した内容をメモリにだけ残す（保存しない・起動のたびに空）
import AppKit

struct InboxItem: Equatable {
    var id: Int
    var text: String
    var date: Date
    var read: Bool
}

// PURE-BEGIN
enum InboxLogic {
    static let maxCount = 50, textLimit = 80

    /// 新しい順に先頭へ。空文字は記録しない。上限を超えた古いものは捨てる
    static func appending(_ items: [InboxItem], text: String, now: Date, nextID: Int) -> [InboxItem] {
        let t = Lines.clean(text, limit: textLimit)
        guard !t.isEmpty else { return items }
        return Array(([InboxItem(id: nextID, text: t, date: now, read: false)] + items).prefix(maxCount))
    }

    static func unread(_ items: [InboxItem]) -> Int { items.lazy.filter { !$0.read }.count }
    static func markAllRead(_ items: [InboxItem]) -> [InboxItem] { items.map { var x = $0; x.read = true; return x } }
    static func markRead(_ items: [InboxItem], id: Int) -> [InboxItem] {
        items.map { var x = $0; if x.id == id { x.read = true }; return x }
    }

    static func title(unread: Int, total: Int) -> String {
        total == 0 ? "通知履歴" : unread > 0 ? "通知履歴（未読 \(unread)／\(total)）" : "通知履歴（\(total)）"
    }

    static func itemTitle(_ i: InboxItem, tz: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP"); f.timeZone = tz; f.dateFormat = "HH:mm"
        return (i.read ? "" : "● ") + f.string(from: i.date) + "  " + String(i.text.prefix(24))
    }
}
// PURE-END

final class Inbox: NSObject, NSMenuDelegate {
    weak var app: App?
    private var items: [InboxItem] = [] {
        didSet { refreshIcon() }
    }
    private let normal = NSImage(systemSymbolName:"pawprint.fill", accessibilityDescription:"Deskpet")
    private let badge = NSImage(systemSymbolName:"bell.badge.fill", accessibilityDescription:"Deskpet 未読あり")
    func refreshIcon() {
        guard let button = app?.item?.button else { return }
        let next = unread > 0 ? (badge ?? normal) : normal
        if button.image !== next { button.image = next }
    }
    private var counter = 0

    init(app: App) { self.app = app; super.init() }

    var unread: Int { InboxLogic.unread(items) }

    func record(_ text: String) {
        counter += 1
        items = InboxLogic.appending(items, text: text, now: Date(), nextID: counter)
    }

    func fillMenu(_ menu: NSMenu) {
        let top = NSMenuItem(title: InboxLogic.title(unread: unread, total: items.count), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.delegate = self
        if items.isEmpty {
            let e = NSMenuItem(title: "まだありません", action: nil, keyEquivalent: ""); e.isEnabled = false
            sub.addItem(e)
        } else {
            for i in items {
                let m = NSMenuItem(title: InboxLogic.itemTitle(i), action: #selector(open(_:)), keyEquivalent: "")
                m.target = self; m.tag = i.id; m.toolTip = i.text
                sub.addItem(m)
            }
            sub.addItem(.separator())
            let r = NSMenuItem(title: "すべて既読にする", action: #selector(readAll), keyEquivalent: ""); r.target = self
            let c = NSMenuItem(title: "履歴を消す", action: #selector(clear), keyEquivalent: ""); c.target = self
            sub.addItem(r); sub.addItem(c)
        }
        top.submenu = sub
        menu.addItem(top)
    }

    @objc private func open(_ sender: NSMenuItem) {
        items = InboxLogic.markRead(items, id: sender.tag)
        if let t = items.first(where: { $0.id == sender.tag })?.text { app?.presentNotice(t) }
    }
    @objc private func readAll() { items = InboxLogic.markAllRead(items) }
    @objc private func clear() { items = [] }
}