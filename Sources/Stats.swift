// 今日の記録：ポモドーロ・できあがり・作業時間を数え、夕方に 1 回だけまとめて伝える
// 保存は defaults "stats" に JSON（直近 14 日）。壊れていたら新しく始める
import AppKit

enum StatEvent { case pomodoroDone, taskDone, autoWatchDone }

// PURE-BEGIN
struct StatsDay: Codable, Equatable {
    var date: String
    var pomodoro = 0
    var task = 0
    var auto = 0
    var workSec = 0

    var isEmpty: Bool { pomodoro == 0 && task == 0 && auto == 0 && workSec < 60 }
}

enum StatsText {
    /// ローカルの yyyy-MM-dd
    static func dayKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 秒 → 「2時間10分」「45分」「2時間」。1 分未満は nil
    static func duration(_ sec: Int, spaced: Bool = false) -> String? {
        let m = sec / 60
        guard m >= 1 else { return nil }
        let h = m / 60, r = m % 60
        let sp = spaced ? " " : ""
        if h == 0 { return "\(r)\(sp)分" }
        if r == 0 { return "\(h)\(sp)時間" }
        return "\(h)\(sp)時間\(sp)\(r)\(sp)分"
    }

    /// 夕方のまとめ。0 の項目は言わない。何も無ければ nil
    static func summary(_ d: StatsDay, tail: String) -> String? {
        var parts: [String] = []
        if d.pomodoro > 0 { parts.append("ポモドーロ \(d.pomodoro) 回") }
        if let t = duration(d.workSec, spaced: true) { parts.append("作業 \(t)") }
        let done = d.task            // 自動見張りの完了も合図の done として task に数えられている（auto は内訳）
        if done > 0 { parts.append("できあがり \(done) 件") }
        guard !parts.isEmpty else { return nil }
        return "今日は" + parts.joined(separator: "、") + "でした。" + tail
    }

    /// メニューの 1 行。全部 0 なら nil
    static func menuLine(_ d: StatsDay) -> String? {
        var parts: [String] = []
        if d.pomodoro > 0 { parts.append("ポモドーロ \(d.pomodoro)") }
        if let t = duration(d.workSec) { parts.append("作業 \(t)") }
        let done = d.task            // 自動見張りの完了も合図の done として task に数えられている（auto は内訳）
        if done > 0 { parts.append("完了 \(done)") }
        return parts.isEmpty ? nil : "今日：" + parts.joined(separator: "・")
    }

    /// 保存した Data → 日々の記録。壊れていたら空。直近 keep 日だけ残す
    static func decode(_ data: Data?, keep: Int = 14) -> [StatsDay] {
        guard let data, let days = try? JSONDecoder().decode([StatsDay].self, from: data) else { return [] }
        return Array(days.sorted { $0.date < $1.date }.suffix(keep))
    }
}
// PURE-END

final class DailyStats {
    weak var app: App?
    private var days: [StatsDay] = []
    private var timer: Timer?
    private var lastTick: Date?
    private let keyData = "stats", keySummaryDay = "statsSummaryDay"

    init(app: App) {
        self.app = app
        days = StatsText.decode(app.defaults.data(forKey: keyData))
    }

    private var summaryHour: Int {
        let h = app?.defaults.object(forKey: "statsSummaryHour") as? Int ?? 18
        return min(max(h, 0), 23)
    }

    /// 今日の記録（無ければ作る）の添字
    private func todayIndex(_ now: Date = Date()) -> Int {
        let k = StatsText.dayKey(now)
        if let i = days.firstIndex(where: { $0.date == k }) { return i }
        days.append(StatsDay(date: k))
        days.sort { $0.date < $1.date }
        if days.count > 14 { days.removeFirst(days.count - 14) }
        return days.firstIndex(where: { $0.date == k }) ?? days.count - 1
    }

    private func save() {
        if let data = try? JSONEncoder().encode(days) { app?.defaults.set(data, forKey: keyData) }
    }

    func start() {
        guard timer == nil, let app else { return }
        lastTick = Date()
        timer = app.every(60) { [weak self] in self?.tick() }
        if let s = ProcessInfo.processInfo.environment["DESKPET_STATS_SUMMARY_SEC"], let n = Double(s), n >= 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + n) { [weak self] in self?.speakSummary(force: true) }
        }
    }

    private func tick() {
        guard let app else { return }
        let now = Date()
        let gap = lastTick.map { now.timeIntervalSince($0) } ?? 0
        lastTick = now
        let i = todayIndex(now)                       // 日付が変われば新しい日になる
        if app.signals.hasWork && gap <= 120 {
            days[i].workSec += 60
            save()
        }
        if Calendar.current.component(.hour, from: now) >= summaryHour,
           app.defaults.string(forKey: keySummaryDay) != days[i].date {
            speakSummary(force: false)
        }
    }

    private func speakSummary(force: Bool) {
        guard let app else { return }
        let d = days[todayIndex()]
        let tail = app.line("stats_summary_tail", "おつかれさまです。")
        guard let text = StatsText.summary(d, tail: tail) else {
            if force { app.speak("今日はまだ記録がありません。", hold: 15) }   // 確認用の口だけ
            return
        }
        if !force { app.defaults.set(d.date, forKey: keySummaryDay) }
        app.speak(text, hold: 15)
    }

    func note(_ e: StatEvent) {
        let i = todayIndex()
        switch e {
        case .pomodoroDone: days[i].pomodoro += 1
        case .taskDone: days[i].task += 1
        case .autoWatchDone: days[i].auto += 1
        }
        save()
    }

    var menuLine: String? { StatsText.menuLine(days[todayIndex()]) }
}
