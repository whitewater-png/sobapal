// 案 28 一緒にいた日数となかよし度。保存は defaults "bond" に JSON（1 項目ずつ壊れに強く読む）。
// ポイントは下がらない・責めない。画面に依存しない部分は PURE、defaults の読み書きは BondStore（Foundation だけ）
import Foundation

// PURE-BEGIN
struct BondData: Equatable {
    var first: String                 // 最初に会った日（この版を最初に起動した日）yyyy-MM-dd
    var points = 0                    // なかよしポイント。下がらない
    var said: [String] = []           // もう言った記念日："d100"（100 日目）・"b2026"（2026 年の誕生日）
    var birthday: String? = nil       // MM-DD（任意）
    var checkin = ""                  // 「その日はじめて」の +1 をもらった日
    var day = ""                      // 下の 2 つ（今日のぶん）がどの日のものか
    var stroke = 0                    // 今日、なでて得たポイント（上限 20）
    var chat = 0                      // 今日、会話で得たポイント（上限 20）
}

enum BondLogic {
    enum Reason { case stroke, chat, pomodoro, daily }

    static let steps = [0, 30, 100, 300, 1000]           // 5 つの段階の入り口
    static let strokeCap = 20, chatCap = 20
    static let maxPoints = 1_000_000_000

    /// 0〜4
    static func stage(_ points: Int) -> Int { steps.lastIndex { points >= $0 } ?? 0 }

    /// 段階 0 → ★☆☆☆☆、段階 4 → ★★★★★
    static func stars(_ stage: Int) -> String {
        let n = min(max(stage, 0), steps.count - 1) + 1
        return String(repeating: "★", count: n) + String(repeating: "☆", count: steps.count - n)
    }

    /// ポイントを足す。なでる +1（1 日 20 まで）・会話 +2（1 日 20 まで）・ポモドーロ +3・その日はじめて +1。下がらない
    static func award(_ d: inout BondData, _ r: Reason, today: String) -> (gained: Int, levelUp: Bool) {
        if d.day != today { d.day = today; d.stroke = 0; d.chat = 0 }
        let before = stage(d.points)
        var gain = 0
        switch r {
        case .stroke: gain = min(1, max(0, strokeCap - d.stroke)); d.stroke += gain
        case .chat: gain = min(2, max(0, chatCap - d.chat)); d.chat += gain
        case .pomodoro: gain = 3
        case .daily: if d.checkin != today { d.checkin = today; gain = 1 }
        }
        d.points = min(d.points + gain, maxPoints)
        return (gain, stage(d.points) > before)
    }

    // MARK: 日付（タイムゾーンや夏時間に左右されない暦の計算）
    static func dayKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func isLeap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
    static func daysIn(month m: Int, year y: Int) -> Int {
        switch m { case 2: return isLeap(y) ? 29 : 28; case 4, 6, 9, 11: return 30; default: return 31 }
    }

    /// "yyyy-MM-dd"（4 けた・2 けた・2 けた。実在する日だけ）
    static func civil(_ s: String) -> (y: Int, m: Int, d: Int)? {
        let p = s.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2,
              s.allSatisfy({ $0 == "-" || ($0.isASCII && $0.isNumber) }),
              let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]),
              y >= 1, (1...12).contains(m), (1...daysIn(month: m, year: y)).contains(d) else { return nil }
        return (y, m, d)
    }

    /// 暦の日を通し番号に（1970-01-01 = 0）
    static func ordinal(y: Int, m: Int, d: Int) -> Int {
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// 一緒にいる日数（会った日が 1 日目）。日付が読めない・時計が戻ったときは 1
    static func days(first: String, today: String) -> Int {
        guard let a = civil(first), let b = civil(today) else { return 1 }
        return max(1, ordinal(y: b.y, m: b.m, d: b.d) - ordinal(y: a.y, m: a.m, d: a.d) + 1)
    }

    /// 記念日：7・30・100・200・365 日目と、以後 1 年（365 日）ごと
    static func isMilestone(_ n: Int) -> Bool { [7, 30, 100, 200, 365].contains(n) || (n > 365 && n % 365 == 0) }

    /// "MM-DD"（実在する日。2/29 も可）。それ以外は nil
    static func validBirthday(_ s: String) -> String? {
        let p = s.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 2, p[0].count == 2, p[1].count == 2, s.allSatisfy({ $0 == "-" || ($0.isASCII && $0.isNumber) }),
              let m = Int(p[0]), let d = Int(p[1]), (1...12).contains(m), (1...daysIn(month: m, year: 2024)).contains(d) else { return nil }
        return s
    }

    /// 今日が誕生日か。2/29 生まれは、うるう年でない年は 2/28 に祝う
    static func isBirthday(_ b: String, y: Int, m: Int, d: Int) -> Bool {
        guard let b = validBirthday(b) else { return false }
        let mmdd = String(format: "%02d-%02d", m, d)
        if mmdd == b { return true }
        return b == "02-29" && !isLeap(y) && mmdd == "02-28"
    }

    /// 今日言うべき（まだ言っていない）もの："d100"（記念日）・"b2026"（誕生日）。記念日が先
    static func due(_ d: BondData, today: String) -> [String] {
        var out: [String] = []
        let n = days(first: d.first, today: today)
        if isMilestone(n), !d.said.contains("d\(n)") { out.append("d\(n)") }
        if let b = d.birthday, let t = civil(today), isBirthday(b, y: t.y, m: t.m, d: t.d), !d.said.contains("b\(t.y)") {
            out.append("b\(t.y)")
        }
        return out
    }

    static func markSaid(_ d: inout BondData, _ key: String) { if !d.said.contains(key) { d.said.append(key) } }

    // MARK: 台詞
    /// その段階で足される既定の台詞（lines.json の bond_1〜bond_4 があればそちらも使う）
    static func defaultLines(stage: Int) -> [String] {
        switch stage {
        // 既存の lines.json と同じく、呼びかけ（あなた・きみ）も自分の呼び方（わたし・ぼく）も使わない（X1・X2）。聞く・音は使わない（このアプリは音を聞かない）
        case 1: return ["いっしょにいると、ほっとします。", "今日も、そばにいますね。", "ここが、好きな場所です。"]
        case 2: return ["お仕事をしているようすを見ていると、安心します。", "最近、いっしょにいるのが当たり前になってきました。", "なでてもらえると、うれしいです。"]
        case 3: return ["いつもいっしょで、心強いです。", "今日はどんな日でしたか。話してくださいね。", "元気でいてくれると、うれしいです。"]
        case 4: return ["ずっといっしょにいられて、しあわせです。", "そばにいると、いちばん落ち着きます。", "これからも、よろしくお願いします。"]
        default: return []
        }
    }

    /// ひとりごとの代わりに、なかよしの台詞を言う確率（段階が上がるほど少しだけ増える）
    static func murmurChance(stage: Int) -> Double {
        switch stage { case 1: return 0.15; case 2: return 0.20; case 3: return 0.25; case 4: return 0.30; default: return 0 }
    }

    /// 記念日の台詞。{n} を日数に。365 日の倍数は「ちょうど N 年」を添える
    static func anniversaryText(days n: Int, template: String) -> String {
        var t = template.replacingOccurrences(of: "{n}", with: String(n))
        if n >= 365 && n % 365 == 0 { t += "ちょうど \(n / 365) 年ですね。" }
        return t
    }

    /// メニューの 1 行（押せない行）
    static func menuLine(_ d: BondData, today: String) -> String {
        "なかよし \(stars(stage(d.points)))・いっしょに \(days(first: d.first, today: today)) 日目"
    }

    // MARK: 保存の形（1 項目ずつ読む）
    /// 保存した Data → なかよしの記録。壊れた項目は初期値にして、ほかの項目は残す。
    /// JSON のオブジェクトとして読めないときだけ broken（呼ぶ側が生データを退避する）。読むときに切り詰めない
    static func decode(_ data: Data?, today: String) -> (data: BondData, broken: Bool) {
        var d = BondData(first: today)
        guard let data, !data.isEmpty else { return (d, false) }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return (d, true) }
        if let f = obj["first"] as? String, civil(f) != nil { d.first = f }
        if let p = obj["points"] as? Int { d.points = min(max(p, 0), maxPoints) }
        if let list = obj["said"] as? [Any] {
            var seen = Set<String>()
            d.said = list.compactMap { $0 as? String }.filter { s in
                guard let h = s.first, h == "d" || h == "b", s.count > 1, s.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
                return seen.insert(s).inserted
            }
        }
        if let b = obj["birthday"] as? String { d.birthday = validBirthday(b) }
        if let c = obj["checkin"] as? String, civil(c) != nil { d.checkin = c }
        if let c = obj["day"] as? String, civil(c) != nil { d.day = c }
        if let s = obj["stroke"] as? Int { d.stroke = min(max(s, 0), strokeCap) }
        if let s = obj["chat"] as? Int { d.chat = min(max(s, 0), chatCap) }
        return (d, false)
    }

    static func encode(_ d: BondData) -> Data {
        var o: [String: Any] = ["first": d.first, "points": d.points, "said": d.said,
                                "checkin": d.checkin, "day": d.day, "stroke": d.stroke, "chat": d.chat]
        if let b = d.birthday { o["birthday"] = b }
        return (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
    }
}
// PURE-END

/// defaults の "bond" を読み書きする（読むたびに読み直す）。読めなかった生データは "bond.broken" に退避する
enum BondStore {
    static let key = "bond"

    /// 読めなかった生データの退避先。すでに退避したものは上書きしない（2 回目の破損で 1 回目を失わない）。
    /// 戻すときは `defaults read jp.ryo.deskpet bond.broken` で中身を見て、直した JSON を `bond` に書く
    static let brokenKey = key + ".broken"

    static func load(_ defaults: UserDefaults, now: Date = Date()) -> BondData {
        let obj = defaults.object(forKey: key)
        var raw: Data?
        if let d = obj as? Data { raw = d } else if let s = obj as? String { raw = Data(s.utf8) }
        var r = BondLogic.decode(raw, today: BondLogic.dayKey(now))
        if obj != nil && raw == nil { r.broken = true }                   // Data でも文字列でもない型で入っていた
        if r.broken, let obj, defaults.object(forKey: brokenKey) == nil {
            defaults.set(raw ?? obj, forKey: brokenKey)
        }
        return r.data
    }

    static func save(_ d: BondData, _ defaults: UserDefaults) { defaults.set(BondLogic.encode(d), forKey: key) }

    /// 設定画面用：誕生日（月・日）。無ければ nil
    static func birthday(_ defaults: UserDefaults) -> (month: Int, day: Int)? {
        guard let b = load(defaults).birthday, let m = Int(b.prefix(2)), let d = Int(b.suffix(2)) else { return nil }
        return (m, d)
    }

    /// 誕生日を保存。month・day が 0 なら空にする。実在しない日付は保存せず false
    @discardableResult
    static func setBirthday(_ defaults: UserDefaults, month: Int, day: Int) -> Bool {
        var d = load(defaults)
        if month == 0 && day == 0 { d.birthday = nil }
        else {
            guard let b = BondLogic.validBirthday(String(format: "%02d-%02d", month, day)) else { return false }
            d.birthday = b
        }
        save(d, defaults)
        return true
    }
}
