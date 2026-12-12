// ポモドーロ：作業 25 分 → 休憩 5 分のくり返し。時刻は Date で持つ（スリープ明けにずれない）
import AppKit

// MARK: 時間計算（純粋）
enum PomoPhase: Equatable { case work, rest }

struct PomoPlan: Equatable {
    var work: TimeInterval
    var rest: TimeInterval

    static let standard = PomoPlan(work: 25 * 60, rest: 5 * 60)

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

    /// now まで進めた状態と、段が変わったか。期限を大きく過ぎていたら段を飛ばして今に合う段から再開（変化は 1 回分）
    func advanced(to now: Date, plan: PomoPlan) -> (state: PomoState, changed: Bool) {
        guard now >= end else { return (self, false) }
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

    func remaining(at now: Date) -> TimeInterval { max(0, end.timeIntervalSince(now)) }
}

enum PomoText {
    /// 「18:20」。秒は切り上げ
    static func clock(_ remaining: TimeInterval) -> String {
        let s = max(0, Int(remaining.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
    /// メニューバー用。休憩中は「休 4:10」
    static func bar(phase: PomoPhase, remaining: TimeInterval) -> String {
        phase == .rest ? "休 " + clock(remaining) : clock(remaining)
    }
    static func minutes(_ remaining: TimeInterval) -> Int { max(0, Int((remaining / 60).rounded(.up))) }

    static func menuTitle(running: Bool, phase: PomoPhase, remaining: TimeInterval, plan: PomoPlan, custom: Bool) -> String {
        if !running {
            return custom ? "ポモドーロを始める（\(Int(plan.work)) 秒）" : "ポモドーロを始める（\(Int(plan.work) / 60) 分）"
        }
        let name = phase == .work ? "作業" : "休憩"
        if custom { return "ポモドーロを止める（\(name) 残り \(Int(remaining.rounded(.up))) 秒）" }
        return "ポモドーロを止める（\(name) 残り \(minutes(remaining)) 分）"
    }
}

// MARK: 本体
final class Pomodoro {
    weak var app: App?
    let plan: PomoPlan
    private let custom: Bool
    private var state: PomoState?
    private var timer: Timer?
    private var savedImage: NSImage?

    init(app: App) {
        self.app = app
        let env = ProcessInfo.processInfo.environment["DESKPET_POMO_SEC"]
        plan = PomoPlan.from(env: env)
        custom = env != nil && plan != .standard
    }

    var running: Bool { state != nil }
    var isFocus: Bool { state?.phase == .work }

    var menuTitle: String {
        let now = Date()
        return PomoText.menuTitle(running: running, phase: state?.phase ?? .work,
                                  remaining: state?.remaining(at: now) ?? 0, plan: plan, custom: custom)
    }

    func start() {}

    func begin() {
        guard let app, state == nil else { return }
        state = PomoState(phase: .work, end: Date().addingTimeInterval(plan.work))
        timer?.invalidate()
        timer = app.every(1) { [weak self] in self?.tick() }
        app.speak(app.line("pomo_start", "はじめましょう。25 分、隣で一緒にがんばりますね。"))
        app.updateRest()
        renderBar()
    }

    func stop() {
        guard state != nil else { return }
        timer?.invalidate(); timer = nil
        state = nil
        guard let app else { return }
        app.speak(app.line("pomo_stop", "ポモドーロを止めました。"))
        app.updateRest()
        restoreBar()
    }

    private func tick() {
        guard let app, let st = state else { return }
        let (next, changed) = st.advanced(to: Date(), plan: plan)
        state = next
        if changed {
            if next.phase == .rest {
                app.stats.note(.pomodoroDone)
                if !app.view.dragging { app.scene.play(.waving, loops: 3) }
                app.speak(app.line("pomo_break", "おつかれさまです。5 分休みましょう。"), hold: 12)
            } else {
                if !app.view.dragging { app.scene.play(.jumping, loops: 1) }
                app.speak(app.line("pomo_back", "休憩おしまいです。また始めましょう。"))
            }
            app.updateRest()
        }
        renderBar()
    }

    // MARK: メニューバー
    private func renderBar() {
        guard let st = state, let button = app?.item?.button else { return }
        if savedImage == nil { savedImage = button.image }
        app?.item.length = NSStatusItem.variableLength
        let text = PomoText.bar(phase: st.phase, remaining: st.remaining(at: Date()))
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
        if let img = savedImage { item.button?.image = img }
        savedImage = nil
    }
}
