// 案 20 朝のひとこと：その日（朝 4 時を境）はじめての「おかえりなさい」か起動時のあいさつを、
// 今日の予定の数と最初の予定（と、オンなら天気）を添えた一言に置き換える。二重には出さない
import AppKit

// PURE-BEGIN 純粋な部分（今日もう言ったか・文の組み立て）
enum MorningLogic {
    static let dayBoundaryHour = 4, titleLimit = 20

    struct Event: Equatable { var title: String; var start: Date }

    /// 朝 4 時を境にした「その日」の印（3:59 までは前の日）
    static func dayKey(_ now: Date, cal: Calendar = .current) -> String {
        let shifted = cal.date(byAdding: .hour, value: -dayBoundaryHour, to: now) ?? now
        let c = cal.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func alreadySaid(stored: String?, now: Date, cal: Calendar = .current) -> Bool {
        guard let stored, !stored.isEmpty else { return false }
        return stored == dayKey(now, cal: cal)
    }

    /// まだ始まっていない予定だけ（すでに始まった予定を「最初は…」と言わない）。始まりの早い順
    static func upcoming(_ events: [Event], now: Date) -> [Event] {
        events.filter { $0.start >= now }.sorted { $0.start < $1.start }
    }

    static func greeting(hour: Int) -> String {
        switch hour { case 4..<11: return "おはようございます。"; case 11..<17: return "こんにちは。"; default: return "こんばんは。" }
    }

    /// 一言。events が nil＝予定は読めない（カレンダーがオフ・未許可）。天気も無ければ nil（置き換えない）
    static func sentence(hour: Int, events: [Event]?, weather: String?, cal: Calendar = .current) -> String? {
        let w = (weather ?? "").trimmingCharacters(in: .whitespaces)
        guard events != nil || !w.isEmpty else { return nil }
        var s = greeting(hour: hour)
        let morning = (4..<11).contains(hour)       // 昼以降は「これから」の分だけを数えているので、そう言う
        if let events {
            if let first = events.min(by: { $0.start < $1.start }) {
                let c = cal.dateComponents([.hour, .minute], from: first.start)
                let t = Lines.clean(first.title, limit: titleLimit)
                s += "\(morning ? "今日の予定は" : "今日のこれからの予定は") \(events.count) 件、最初は \(c.hour ?? 0):\(String(format: "%02d", c.minute ?? 0))「\(t.isEmpty ? "予定" : t)」です。"
            } else { s += morning ? "今日は予定がありません。" : "今日はもう予定がありません。" }
        }
        if !w.isEmpty { s += "今日の天気は、\(w)です。" }
        return s
    }
}
// PURE-END

final class MorningBox: NSObject {
    weak var app: App?
    enum Source { case launch, welcomeBack }
    /// 天気の取得（試験では差し替えて、本物に送らない）
    var fetchWeather: (String, @escaping (String?) -> Void) -> Void = { WeatherService.fetch(place: $0, completion: $1) }
    /// 今日の予定（カレンダーがオフ・未許可なら nil）。試験では差し替える（EventKit の許可が要らないように）
    var eventsProvider: (Date) -> [MorningLogic.Event]? = { _ in nil }
    static let sayKey = "morningDay", weatherDayKey = "weatherDay", weatherTextKey = "weatherText"

    init(app: App) {
        self.app = app; super.init()
        eventsProvider = { [weak app] now in app?.calendar.todaysEvents(now: now) }
    }

    /// その日はじめてなら、一言を出す（天気を待つときは最大 5 秒後に出す）。置き換えたら true（呼び出し側は通常のあいさつを出さない）
    @discardableResult
    func greet(_ source: Source, now: Date = Date()) -> Bool {
        guard let app, app.panel != nil else { return false }
        let d = app.defaults
        guard !MorningLogic.alreadySaid(stored: d.string(forKey: Self.sayKey), now: now),
              app.chatty,                                                       // 「ときどき話しかける」がオフなら、いつものあいさつの判断（＝黙る）に任せる
              !app.quiet.holding, !app.mo.concealed else { return false }       // 邪魔しない・隠れているときは、その日の分を残しておく
        let events = eventsProvider(now).map { MorningLogic.upcoming($0, now: now) }
        let place = (d.object(forKey: "weatherPlace") as? String ?? "").trimmingCharacters(in: .whitespaces)
        let weatherWanted = (d.object(forKey: "weatherOn") as? Bool ?? false) && !place.isEmpty
        guard events != nil || weatherWanted else { return false }              // 予定も天気も添えられないなら、いつものあいさつのまま
        d.set(MorningLogic.dayKey(now), forKey: Self.sayKey)                     // 先に覚える（天気を待つ間に別のあいさつが重ならないように）
        let hour = Calendar.current.component(.hour, from: now)
        let finish: (String?) -> Void = { [weak self] weather in
            guard let self, let app = self.app else { return }
            // 添えるものが何も無かった（天気だけがオンで取得に失敗した）ときは、いつものあいさつを出す
            guard let text = MorningLogic.sentence(hour: hour, events: events, weather: weather) else {
                app.say(source == .launch ? "hello_" + Lines.partOfDay() : "welcome_back"); return
            }
            app.presentNotice(text, hold: 14)
        }
        guard weatherWanted else { finish(nil); return true }
        // 天気は 1 日 1 回だけ取り、その日の結果（失敗も）を覚える
        let today = MorningLogic.dayKey(now)
        if d.string(forKey: Self.weatherDayKey) == today { finish(d.string(forKey: Self.weatherTextKey)); return true }
        fetchWeather(place) { [weak self] w in
            self?.app?.defaults.set(today, forKey: Self.weatherDayKey)
            self?.app?.defaults.set(w ?? "", forKey: Self.weatherTextKey)
            finish(w)
        }
        return true
    }
}
