// ポモドーロ：作業 25 分 → 休憩 5 分のくり返し。時刻は Date で持つ（スリープ明けにずれない）
import AppKit

// MARK: 時間計算（純粋）
// PURE-BEGIN
enum PomoPhase: Equatable { case work, rest }

struct PomoPlan: Equatable {
    var work: TimeInterval
    var rest: TimeInterval

    static let standard = PomoPlan(work: 25 * 60, rest: 5 * 60)

    static let workRange = 1...90, restRange = 1...30

    /// 設定（分）から。未設定・範囲外は既定値／範囲内に丸める
    static func from(workMinutes: Int?, restMinutes: Int?) -> PomoPlan {
        let w = min(max(workMinutes ?? 25, workRange.lowerBound), workRange.upperBound)
        let r = min(max(restMinutes ?? 5, restRange.lowerBound), restRange.upperBound)
        return PomoPlan(work: TimeInterval(w * 60), rest: TimeInterval(r * 60))
    }

    /// 環境変数 DESKPET_POMO_SEC（確認用）。作業=その秒数、休憩=その 1/5（最小 1 秒）
    static func from(env: String?) -> PomoPlan {
        guard let s = env, let v = Double(s.trimmingCharacters(in: .whitespaces)), v.isFinite else { return .standard }
        let w = max(1, v.rounded())
        return PomoPlan(work: w, rest: max(1, (w / 5).rounded()))
    }

    func duration(_ p: PomoPhase) -> TimeInterval { p == .work ? work : rest }
    var cycle: TimeInterval { work + rest }
}

struct PomoState: Equatable {
    var phase: PomoPhase
    var end: Date
    /// 一時停止中は残り秒数（end は無効）。nil なら動いている
    var paused: TimeInterval? = nil

    func pausing(at now: Date) -> PomoState {
        guard paused == nil else { return self }
        var s = self; s.paused = remaining(at: now); return s
    }
    func resuming(at now: Date) -> PomoState {
        guard let r = paused else { return self }
        return PomoState(phase: phase, end: now.addingTimeInterval(r), paused: nil)
    }

    /// now まで進めた状態と、段が変わったか。期限を大きく過ぎていたら段を飛ばして今に合う段から再開（変化は 1 回分）
    func advanced(to now: Date, plan: PomoPlan) -> (state: PomoState, changed: Bool) {
        guard paused == nil, now >= end else { return (self, false) }
        let next: PomoPhase = phase == .work ? .rest : .work
        let nextEnd = end.addingTimeInterval(plan.duration(next))
        if now < nextEnd { return (PomoState(phase: next, end: nextEnd), true) }
        // 2 段以上過ぎている：next の開始（= end）から数えて、周期の中のどこにいるか
        let pos = now.timeIntervalSince(end).truncatingRemainder(dividingBy: plan.cycle)
        let cur: PomoPhase
        let curEnd: Date
        if pos < plan.duration(next) {
            cur = next; curEnd = now.addingTimeInterval(plan.duration(next) - pos)
        } else {
            cur = phase; curEnd = now.addingTimeInterval(plan.cycle - pos)
        }
        return (PomoState(phase: cur, end: curEnd), cur != phase)
    }

    func remaining(at now: Date) -> TimeInterval { paused ?? max(0, end.timeIntervalSince(now)) }
}

enum PomoText {
    /// 「18:20」。秒は切り上げ
    static func clock(_ remaining: TimeInterval) -> String {
        let s = max(0, Int(remaining.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
    /// メニューバー用。休憩中は「休 4:10」
    static func bar(phase: PomoPhase, remaining: TimeInterval, paused: Bool = false) -> String {
        (paused ? "⏸ " : "") + (phase == .rest ? "休 " + clock(remaining) : clock(remaining))
    }
    static func minutes(_ remaining: TimeInterval) -> Int { max(0, Int((remaining / 60).rounded(.up))) }

    static func pauseTitle(paused: Bool) -> String { paused ? "ポモドーロを再開する" : "ポモドーロを一時停止する" }

    static func menuTitle(running: Bool, phase: PomoPhase, remaining: TimeInterval, plan: PomoPlan, custom: Bool, paused: Bool = false) -> String {
        if !running {
            return custom ? "ポモドーロを始める（\(Int(plan.work)) 秒）" : "ポモドーロを始める（\(Int(plan.work) / 60) 分）"
        }
        let name = (phase == .work ? "作業" : "休憩") + (paused ? "・停止中" : "")
        if custom { return "ポモドーロを止める（\(name) 残り \(Int(remaining.rounded(.up))) 秒）" }
        return "ポモドーロを止める（\(name) 残り \(minutes(remaining)) 分）"
    }
}

// PURE-END

// MARK: 本体
final class Pomodoro {
    weak var app: App?
    private(set) var plan: PomoPlan
    private var custom: Bool
    private var state: PomoState?
    private var timer: Timer?

    init(app: App) {
        self.app = app
        let env = ProcessInfo.processInfo.environment["DESKPET_POMO_SEC"]
        plan = PomoPlan.from(env: env)
        custom = env != nil && plan != .standard
    }

    /// 環境変数（確認用）が無ければ、設定の workMinutes / restMinutes を読む。動いている最中は変えない
    private func refreshPlan() {
        guard ProcessInfo.processInfo.environment["DESKPET_POMO_SEC"] == nil, let d = app?.defaults else { return }
        plan = PomoPlan.from(workMinutes: d.object(forKey: "workMinutes") as? Int,
                             restMinutes: d.object(forKey: "restMinutes") as? Int)
        custom = false
    }

    var paused: Bool { state?.paused != nil }

    var pauseMenuTitle: String { PomoText.pauseTitle(paused: paused) }

    /// 一時停止 ⇄ 再開（動いていなければ何もしない）
    func togglePause() {
        guard let st = state else { return }
        let now = Date()
        state = st.paused == nil ? st.pausing(at: now) : st.resuming(at: now)
        renderBar()
        app?.refreshAmbientRing()
    }

    var running: Bool { state != nil }
    var isFocus: Bool { state?.phase == .work && state?.paused == nil }
    /// アンビエントリング用の残り割合（0.0〜1.0）
    var progressFraction: (work: Double?, rest: Double?) {
        guard let st = state else { return (nil, nil) }
        let rem = st.remaining(at: Date())
        switch st.phase {
        case .work: return (plan.work > 0 ? rem / plan.work : nil, nil)
        case .rest: return (nil, plan.rest > 0 ? rem / plan.rest : nil)
        }
    }

    var menuTitle: String {
        let now = Date()
        return PomoText.menuTitle(running: running, phase: state?.phase ?? .work,
                                  remaining: state?.remaining(at: now) ?? 0, plan: running ? plan : upcomingPlan, custom: custom, paused: paused)
    }

    private var upcomingPlan: PomoPlan {
        guard ProcessInfo.processInfo.environment["DESKPET_POMO_SEC"] == nil, let d = app?.defaults else { return plan }
        return PomoPlan.from(workMinutes: d.object(forKey: "workMinutes") as? Int,
                             restMinutes: d.object(forKey: "restMinutes") as? Int)
    }

    func start() {}

    func begin() {
        guard let app, state == nil else { return }
        refreshPlan()
        state = PomoState(phase: .work, end: Date().addingTimeInterval(plan.work))
        timer?.invalidate()
        timer = app.every(1) { [weak self] in self?.tick() }
        app.speak(app.line("pomo_start", "はじめましょう。25 分、隣で一緒にがんばりますね。").replacingOccurrences(of:"25 分",with:"\(Int(plan.work) / 60) 分"))
        app.updateRest()
        renderBar()
        app.refreshAmbientRing()
    }

    func stop() {
        guard state != nil else { return }
        timer?.invalidate(); timer = nil
        state = nil
        guard let app else { return }
        app.speak(app.line("pomo_stop", "ポモドーロを止めました。"))
        app.updateRest()
        restoreBar()
        app.refreshAmbientRing()
    }

    private func tick() {
        guard let app, let st = state, st.paused == nil else { return }
        let (next, changed) = st.advanced(to: Date(), plan: plan)
        state = next
        if changed {
            if next.phase == .rest {
                app.stats.note(.pomodoroDone)
                if !app.view.dragging { app.scene.play(.waving, loops: 3) }
                app.speak(app.line("pomo_break", "おつかれさまです。5 分休みましょう。").replacingOccurrences(of:"5 分",with:"\(max(1,Int(plan.rest) / 60)) 分"), hold: 12)
            } else {
                if !app.view.dragging { app.scene.play(.jumping, loops: 1) }
                app.speak(app.line("pomo_back", "休憩おしまいです。また始めましょう。"))
            }
            app.updateRest()
        }
        renderBar()
        app.refreshAmbientRing()
    }

    // MARK: メニューバー
    private func renderBar() {
        guard let st = state, let button = app?.item?.button else { return }
        app?.item.length = NSStatusItem.variableLength
        let text = PomoText.bar(phase: st.phase, remaining: st.remaining(at: Date()), paused: st.paused != nil)
        button.imagePosition = .imageLeading
        button.attributedTitle = NSAttributedString(string: " " + text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)])
    }

    private func restoreBar() {
        guard let item = app?.item else { return }
        item.length = NSStatusItem.squareLength
        item.button?.attributedTitle = NSAttributedString(string: "")
        item.button?.title = ""
        item.button?.imagePosition = .imageOnly
    }
}