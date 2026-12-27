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
    var keys = 0                  // 打鍵の回数（案 13）。1 日の合計だけ。古い記録には無い

    var isEmpty: Bool { pomodoro == 0 && task == 0 && auto == 0 && workSec < 60 && keys == 0 }

    enum CodingKeys: String, CodingKey { case date, pomodoro, task, auto, workSec, keys }
}

extension StatsDay {
    /// keys の無い古い記録も読める（足した項目は無ければ 0）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        pomodoro = try c.decodeIfPresent(Int.self, forKey: .pomodoro) ?? 0
        task = try c.decodeIfPresent(Int.self, forKey: .task) ?? 0
        auto = try c.decodeIfPresent(Int.self, forKey: .auto) ?? 0
        workSec = try c.decodeIfPresent(Int.self, forKey: .workSec) ?? 0
        keys = max(0, try c.decodeIfPresent(Int.self, forKey: .keys) ?? 0)
    }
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

    /// キーを打った回数だけの日（ほかの記録が無い日）は、この回数以上のときだけまとめに入れる（数回の打鍵で 18 時に話しかけない）
    static let typingOnlyMin = 500
    /// 表示の言い方（専門語の「打鍵」を避ける）
    static let keysLabel = "キーを打った回数"

    /// 夕方のまとめ。0 の項目は言わない。何も無ければ nil
    static func summary(_ d: StatsDay, tail: String) -> String? {
        var parts: [String] = []
        if d.pomodoro > 0 { parts.append("ポモドーロ \(d.pomodoro) 回") }
        if let t = duration(d.workSec, spaced: true) { parts.append("作業 \(t)") }
        let done = d.task            // 自動見張りの完了も合図の done として task に数えられている（auto は内訳）
        if done > 0 { parts.append("できあがり \(done) 件") }
        if d.keys > 0 && (!parts.isEmpty || d.keys >= typingOnlyMin) { parts.append("\(keysLabel) \(KeyCountLogic.amount(d.keys))") }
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
        if d.keys > 0 { parts.append("\(keysLabel) \(KeyCountLogic.amount(d.keys))") }
        return parts.isEmpty ? nil : "今日：" + parts.joined(separator: "・")
    }

    /// 今日の記録の添字（無ければ作る）。直近 keep 日だけ残す
    static func index(of key: String, in days: inout [StatsDay], keep: Int = 14) -> Int {
        if let i = days.firstIndex(where: { $0.date == key }) { return i }
        days.append(StatsDay(date: key))
        days.sort { $0.date < $1.date }
        if days.count > keep { days.removeFirst(days.count - keep) }
        return days.firstIndex(where: { $0.date == key }) ?? days.count - 1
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
    var keyCounter = KeyCounter()                     // 案 13：打鍵の回数（KeyCount.swift）。確認用アプリが読み取りを差し替える

    /// 設定 keyCount（既定オン）。キーの中身は読まず、回数だけ数える
    var keyCountOn: Bool { app?.defaults.object(forKey: "keyCount") as? Bool ?? true }
    /// 設定 typingQuiet（既定オン）。たくさん打っている間はひとりごとを見送る（知らせは止めない）
    var typingBusy: Bool {
        if app?.meltypeBridge.isWritingFlow == true { return true }
        guard keyCountOn, app?.defaults.object(forKey: "typingQuiet") as? Bool ?? true else { return false }
        return keyCounter.busy()
    }
    /// 確認用：今日の回数
    var keysToday: Int { days[todayIndex()].keys }

    init(app: App) {
        self.app = app
        days = StatsText.decode(app.defaults.data(forKey: keyData))
    }

    /// 保存した記録を読み直す（確認用アプリが記録を先に書いたあとで使う）
    func reload() { days = StatsText.decode(app?.defaults.data(forKey: keyData)) }

    private var summaryHour: Int {
        let h = app?.defaults.object(forKey: "statsSummaryHour") as? Int ?? 18
        return min(max(h, 0), 23)
    }

    /// 今日の記録（無ければ作る）の添字
    private func todayIndex(_ now: Date = Date()) -> Int {
        StatsText.index(of: StatsText.dayKey(now), in: &days)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(days) { app?.defaults.set(data, forKey: keyData) }
    }

    func start() {
        guard timer == nil, let app else { return }
        lastTick = Date()
        if keyCountOn { keyCounter.sample() }        // 基準だけ覚える（最初の 1 分から数えられる）
        timer = app.every(60) { [weak self] in self?.tick() }
        if let s = ProcessInfo.processInfo.environment["DESKPET_STATS_SUMMARY_SEC"], let n = Double(s), n >= 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + n) { [weak self] in self?.speakSummary(force: true) }
        }
    }

    func tick() {                                     // 確認用アプリ（tools/test_live_bond.sh）からも呼ぶ
        guard let app else { return }
        let now = Date()
        let gap = lastTick.map { now.timeIntervalSince($0) } ?? 0
        lastTick = now
        let i = todayIndex(now)                       // 日付が変われば新しい日になる
        if app.signals.hasWork && gap <= 120 {
            days[i].workSec += 60
            save()
        }
        sampleKeys(into: i)
        app.bond.tick()                               // 案 28：日付が変わったら +1、記念日・誕生日（BondBox）
        if Calendar.current.component(.hour, from: now) >= summaryHour,
           app.defaults.string(forKey: keySummaryDay) != days[i].date {
            speakSummary(force: false)
        }
    }

    /// 案 13：1 分おきに打鍵の回数の差を今日に足す
    private func sampleKeys(into i: Int) {
        guard keyCountOn else { keyCounter.forget(); return }
        let d = keyCounter.sample()
        if d > 0 { days[i].keys += d; save() }
    }

    private func speakSummary(force: Bool) {
        guard let app else { return }
        let d = shown(days[todayIndex()])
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
        case .pomodoroDone: days[i].pomodoro += 1; app?.bond.add(.pomodoro)   // 案 28：ポモドーロをやり切った +3
        case .taskDone: days[i].task += 1
        case .autoWatchDone: days[i].auto += 1
        }
        save()
    }

    /// 打鍵を数えない設定のときは、残っている回数も出さない
    private func shown(_ d: StatsDay) -> StatsDay {
        var d = d
        if !keyCountOn { d.keys = 0 }
        return d
    }

    var menuLine: String? { StatsText.menuLine(shown(days[todayIndex()])) }
    /// 今日の記録（打鍵を数えない設定のときは打鍵 0）。案 19 のホバーの吹き出しが読む
    var todayRecord: StatsDay { shown(days[todayIndex()]) }
}
