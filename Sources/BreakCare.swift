// 案 14 休憩の声かけを選べるように：間隔（30〜120 分・15 分刻み）・目の休憩（20 分ごと）・今日はもう言わない
import AppKit
import SwiftUI

// PURE-BEGIN 純粋な部分（間隔・目の休憩・今日は言わない）
enum BreakLogic {
    static let range = 30...120, step = 15, defaultMinutes = 60, eyeEvery = 20

    /// 設定値 → 実際の間隔。範囲に収め、30 から 15 分刻みに丸める。未設定は 60
    static func interval(_ v: Int?) -> Int {
        guard let v else { return defaultMinutes }
        let c = min(max(v, range.lowerBound), range.upperBound)
        let k = Int((Double(c - range.lowerBound) / Double(step)).rounded())
        return range.lowerBound + k * step
    }

    /// 「最後に声をかけた（または見送った）節目の分」。数え直すときは State() に戻す
    struct State: Equatable { var restAt = 0, eyeAt = 0 }
    enum Action: Equatable { case none, rest, eye }

    /// 連続作業 elapsedMin 分のときに何を言うか。節目の分（間隔の倍数・20 の倍数）を初めて越えた回だけ言う。
    /// 休憩と目の休憩が同じ回なら休憩だけ。目の休憩がオフの間も節目は進める（オンにした直後にまとめて言わない）
    static func decide(elapsedMin: Int, state: State, interval every: Int, eye: Bool) -> (action: Action, state: State) {
        let iv = interval(every), e = max(0, elapsedMin)
        let restMark = e / iv * iv, eyeMark = e / eyeEvery * eyeEvery
        var s = state, a = Action.none
        if restMark > state.restAt { a = .rest }
        else if eye && eyeMark > state.eyeAt { a = .eye }
        s.restAt = max(state.restAt, restMark)
        s.eyeAt = max(state.eyeAt, eyeMark)
        return (a, s)
    }

    /// 言うか：今日はもう言わない・邪魔しないモード中・隠れている間は、預けずに捨てる（後でまとめて言わない）
    static func shouldSpeak(mutedToday: Bool, quiet: Bool, concealed: Bool) -> Bool { !(mutedToday || quiet || concealed) }

    // 今日はもう言わない：その日の日付を覚える。0 時を過ぎると日付が合わなくなって自然に戻る
    static func dayKey(_ d: Date, cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func muted(stored: String?, now: Date, cal: Calendar = .current) -> Bool {
        guard let stored, !stored.isEmpty else { return false }
        return stored == dayKey(now, cal: cal)
    }
    /// メニューを押したあとの保存値（言わない→戻す、戻す→今日は言わない）
    static func toggled(stored: String?, now: Date, cal: Calendar = .current) -> String {
        muted(stored: stored, now: now, cal: cal) ? "" : dayKey(now, cal: cal)
    }
}
// PURE-END

extension App {
    static let breakMutedKey = "breakMutedDay"
    var breakMinutes: Int { BreakLogic.interval(defaults.object(forKey: "breakMinutes") as? Int) }
    var eyeBreakOn: Bool { defaults.object(forKey: "eyeBreak") as? Bool ?? false }
    var breakMutedToday: Bool { BreakLogic.muted(stored: defaults.string(forKey: Self.breakMutedKey), now: Date()) }

    /// メニュー「今日はもう休憩を言わない」（チェックつき。もう一度押すと戻る）
    @objc func toggleBreakMute() {
        let v = BreakLogic.toggled(stored: defaults.string(forKey: Self.breakMutedKey), now: Date())
        defaults.set(v, forKey: Self.breakMutedKey)
        speak(v.isEmpty ? line("break_unmute_ok", "休憩の声かけを戻しました。") : line("break_mute_ok", "わかりました。今日はもう休憩を言いません。"))
    }
}

/// 設定画面「見守り・時間」のカード
struct BreakCareCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("休憩の声かけ", footer: "続けて作業した時間がこれを超えるたびに、1 回だけ声をかけます。邪魔しないモード中は言いません。メニューから「今日はもう言わない」も選べます。") {
            Row(title: "休憩をすすめる間隔", detail: nil) {
                HStack(spacing: 6) {
                    Text("\(BreakLogic.interval(m.int("breakMinutes"))) 分").font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary)
                    Stepper("", value: m.binding("breakMinutes", m.int), in: BreakLogic.range, step: BreakLogic.step).labelsHidden()
                }
            }
            KeyToggleRow(m: m, key: "eyeBreak", title: "目の休憩", detail: "20 分ごとに「20 秒だけ、遠くを見ませんか」と言います", last: true)
        }
    }
}
