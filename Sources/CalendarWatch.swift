// 次の予定の 5 分前に知らせる（EventKit）。権限はメニューでオンにしたときだけ求める
import AppKit
import EventKit

// PURE-BEGIN
enum CalendarText {
    static let leadSec: TimeInterval = 5 * 60
    /// 知らせる範囲か（開始の 5 分前〜開始時刻）
    static func inWindow(remaining: TimeInterval) -> Bool { remaining <= leadSec && remaining >= 0 }

    /// 残り秒数 → 台詞。1 分未満は「まもなく」、5 分以上は 5 分
    static func message(title: String, remaining: TimeInterval) -> String {
        let t = title.isEmpty ? "予定" : title
        if remaining < 60 { return "まもなく「\(t)」です。" }
        let m = min(5, Int((remaining / 60).rounded(.up)))
        return "\(m) 分後に「\(t)」があります。"
    }

    /// 二重に出さないための印
    static func key(id: String, start: Date) -> String { "\(id)@\(Int(start.timeIntervalSince1970))" }
}
// PURE-END

final class CalendarWatch {
    weak var app: App?
    private let store = EKEventStore()
    private var timer: Timer?
    private var told: [String: Date] = [:]          // 印 → 開始時刻

    init(app: App) { self.app = app }

    /// オン・オフ。オンにしたときだけ権限を求める
    var enabled: Bool {
        get { app?.defaults.bool(forKey: "calendar") ?? false }
        set {
            guard let app else { return }
            if !newValue { app.defaults.set(false, forKey: "calendar"); stop(); return }
            app.defaults.set(true, forKey: "calendar")
            requestAccess { [weak self] ok in
                guard let self, let app = self.app else { return }
                if ok { self.begin() } else {
                    app.defaults.set(false, forKey: "calendar")
                    app.speak("カレンダーを見る許可がありませんでした。システム設定の「プライバシーとセキュリティ」→「カレンダー」で許可できます。")
                }
            }
        }
    }

    private func requestAccess(_ done: @escaping (Bool) -> Void) {
        // Dock に出ないアプリは、前に出ていないと許可のダイアログが出るのが遅れる（2026-12 実機）
        NSApp.activate(ignoringOtherApps: true)
        let reply: (Bool, Error?) -> Void = { ok, _ in DispatchQueue.main.async { done(ok) } }
        if #available(macOS 14.0, *) { store.requestFullAccessToEvents(completion: reply) }
        else { store.requestAccess(to: .event, completion: reply) }
    }

    private var authorized: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return s == .fullAccess }
        return s == .authorized
    }

    /// 起動時：オンで、すでに許可済みのときだけ始める（ここでは求めない）
    func start() {
        guard enabled, authorized else { return }
        begin()
    }

    private var changeObserver: NSObjectProtocol?   // addObserver(forName:) の戻り値でしか外せない

    private func begin() {
        guard timer == nil, let app else { return }
        timer = app.every(30) { [weak self] in self?.check() }
        if let o = changeObserver { NotificationCenter.default.removeObserver(o) }
        changeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.check()
        }
        check()
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        if let o = changeObserver { NotificationCenter.default.removeObserver(o); changeObserver = nil }
    }

    private func declined(_ e: EKEvent) -> Bool {
        e.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    /// 朝のひとこと用：いまから 24 時までの予定（終日・取り消し・辞退を除く）。カレンダーがオフ・未許可なら nil（何も読まない）
    func todaysEvents(now: Date = Date()) -> [MorningLogic.Event]? {
        guard enabled, authorized else { return nil }
        let cal = Calendar.current
        guard let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) else { return nil }
        let pred = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        return store.events(matching: pred)
            .filter { !$0.isAllDay && $0.status != .canceled && !declined($0) && $0.startDate != nil }
            .map { MorningLogic.Event(title: $0.title ?? "", start: $0.startDate) }
    }

    private func check() {
        guard let app, enabled, authorized else { return }
        let now = Date()
        told = told.filter { $0.value > now.addingTimeInterval(-3600) }     // 古い印は捨てる
        let pred = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(6 * 60), calendars: nil)
        let events = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.status != .canceled && !declined($0) }
            .sorted { $0.startDate < $1.startDate }
        for e in events {
            guard let start = e.startDate else { continue }
            let remaining = start.timeIntervalSince(now)
            guard CalendarText.inWindow(remaining: remaining) else { continue }
            let k = CalendarText.key(id: e.eventIdentifier ?? e.title ?? "", start: start)
            if told[k] != nil { continue }
            told[k] = start
            let title = Lines.clean(e.title ?? "", limit: 40)
            app.speak(CalendarText.message(title: title, remaining: remaining), hold: 20, lock: true)
            app.bubbleActions.offer(.calendar(title: title))                     // 案 15：「5 分後にもう一度」
            if !app.view.dragging { app.scene.play(.waving, loops: 2) }
            break                                                           // 1 回に 1 件（次は次の判定で）
        }
    }
}
