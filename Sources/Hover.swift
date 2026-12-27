// 案 19 のせるだけで今日の様子：マウスをキャラの上に 1 秒そのままにすると、小さな吹き出しに今日の様子を 1 行。離れたら消す
// ・作業時間・ポモドーロの数は今日の記録（Stats）、打鍵は案 13 の回数（あれば）。次の予定は、カレンダーがオンで許可済みのときだけ 2 行目に足す
// ・出さないとき：画面共有中・邪魔しないモード中・ドラッグ中（押している間）・頭なで（マウスの往復）の最中と直後・ほかの吹き出しが出ているとき・隠れているとき・飛んでいるとき
// ・吹き出しは通常の吹き出しとは別の小さな窓（クリックは下へ通す）。通知履歴（inbox）には入れない
// ・マウスの入口は IdleGovernor の pointerEvent / pointerStep（描いていない間も届く）と描画のたびの frame。1 秒たったかは自分のタイマーでも見る
import AppKit

// PURE-BEGIN 純粋な部分（数え方・出さない条件・文の組み立て）
enum HoverPure {
    static let delay = 1.0                           // この秒数そのままで出す
    static let radius = 8.0                          // 手ぶれとみなす範囲（pt）。これより動いたら数え直し
    static let strokeQuiet = 8.0                     // 頭なでが成立してから出さない秒数（頭なで側の「成立後 8 秒は無反応」と同じ）
    static let titleLimit = 20

    struct State: Equatable {
        var anchor: CGPoint? = nil                   // 数え始めたマウスの位置
        var since = 0.0                              // 数え始めた時刻
        var shown = false
    }
    struct Input { var mouse: CGPoint; var over: Bool; var blocked: Bool; var now: Double }
    enum Action: Equatable { case none, show, hide }

    /// 出さない状況（どれか 1 つでもあれば出さない・出していたら消す）
    struct Block {
        var sharing = false, quiet = false, dragging = false, pressed = false
        var strokeRecent = false, otherBubble = false, concealed = false, disabled = false, flying = false
        var any: Bool { sharing || quiet || dragging || pressed || strokeRecent || otherBubble || concealed || disabled || flying }
    }

    /// 1 回分の判定。体の上（over）で、出さない状況でなく、8pt 以内で 1 秒そのままなら .show。出している間は体の上にいる限り出し続ける
    static func step(_ s: State, _ i: Input) -> (State, Action) {
        guard i.over, !i.blocked else { return (State(), s.shown ? .hide : .none) }
        if s.shown { return (s, .none) }
        guard let a = s.anchor, hypot(i.mouse.x - a.x, i.mouse.y - a.y) <= radius else {
            return (State(anchor: i.mouse, since: i.now, shown: false), .none)     // 乗った・大きく動いた：ここから数え直し
        }
        if i.now - s.since >= delay { var n = s; n.shown = true; return (n, .show) }
        return (s, .none)
    }

    /// 次に出してよくなる時刻（数えているときだけ）。タイマーをこの時刻に合わせる
    static func dueTime(_ s: State) -> Double? { s.anchor != nil && !s.shown ? s.since + delay : nil }

    struct NextEvent: Equatable { var time: String; var title: String }

    /// 1 行の文。0 の項目は言わない。何も言うことが無ければ nil（出さない）。進捗・次の予定があれば下の行に足す
    static func sentence(workSec: Int, pomodoro: Int, keys: Int, keysOn: Bool, next: NextEvent?,
                         activeJob: String? = nil, pomoText: String? = nil) -> String? {
        var parts: [String] = []
        if let t = StatsText.duration(workSec, spaced: true) { parts.append("作業 \(t)") }
        if pomodoro > 0 { parts.append("ポモドーロ \(pomodoro) 回") }
        if keysOn, keys > 0 { parts.append("\(StatsText.keysLabel) \(KeyCountLogic.amount(keys))") }
        var lines: [String] = []
        if !parts.isEmpty { lines.append(parts.joined(separator: "・")) }
        var progress: [String] = []
        if let p = pomoText.map({ Lines.clean($0, limit: 40) }), !p.isEmpty { progress.append(p) }
        if let j = activeJob.map({ Lines.clean($0, limit: 40) }), !j.isEmpty { progress.append(j) }
        if !progress.isEmpty { lines.append(progress.joined(separator: "・")) }
        if let n = next {
            let title = Lines.clean(n.title, limit: titleLimit)
            lines.append("次の予定 \(n.time)" + (title.isEmpty ? "" : " \(title)"))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// ポモドーロの状態と表示文字からホバー用の短い進捗文を作る（例: "集中 残り 14:20"）
    static func formatPomo(running: Bool, paused: Bool, isFocus: Bool, barTitle: String?, menuTitle: String? = nil) -> String? {
        guard running else { return nil }
        if let raw = barTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            var s = raw
            var isPaused = paused
            if s.hasPrefix("⏸") {
                isPaused = true
                s = s.dropFirst().trimmingCharacters(in: .whitespaces)
            }
            var isRest = !isFocus && !paused
            if s.hasPrefix("休") {
                isRest = true
                s = s.dropFirst().trimmingCharacters(in: .whitespaces)
            } else if isFocus {
                isRest = false
            }
            if !s.isEmpty {
                let phase = (isRest ? "休憩" : "集中") + (isPaused ? "・停止中" : "")
                return "\(phase) 残り \(s)"
            }
        }
        if let m = menuTitle, let l = m.firstIndex(of: "（"), let r = m.lastIndex(of: "）"), l < r {
            let inner = String(m[m.index(after: l)..<r]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty { return inner }
        }
        return (isFocus ? "集中中" : "ポモドーロ実行中") + (paused ? "（停止中）" : "")
    }

    /// 候補の中から最初の非空テキストを返す
    static func firstNonEmpty(_ candidates: [String?]) -> String? {
        for c in candidates {
            if let s = c?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        }
        return nil
    }
}
// PURE-END

/// 小さな吹き出し（通常の吹き出しとは別の窓。クリックは下のアプリへ通す）
final class HoverPanel: NSPanel {
    let bubble = BubbleView()
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        bubble.widthLimit = 340                                  // 「作業 1 時間 20 分・ポモドーロ 2 回・キーを打った回数 1.2 万回」が 1 行に収まる幅
        contentView = bubble
    }
    override var canBecomeKey: Bool { false }

    func show(_ text: String, near pet: NSRect) {
        setContentSize(bubble.layout(text, typing: false))        // 一気に出す（1 文字ずつ出さない）
        bubble.needsDisplay = true
        let s = (NSScreen.screens.first { $0.frame.intersects(pet) } ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let w = frame.width, h = frame.height
        let x = min(max(pet.midX - w / 2, s.minX + 4), s.maxX - w - 4)
        let y = min(pet.minY + pet.height * 0.80, s.maxY - h)
        setFrameOrigin(CGPoint(x: x, y: y))
        bubble.tailX = pet.midX - x
        alphaValue = 1
        orderFrontRegardless()
    }
    func hideNow() { if isVisible { orderOut(nil) } }
}

final class HoverBox {
    weak var app: App?
    private(set) var state = HoverPure.State()
    private(set) var lastText: String?                    // 確認用：最後に出した文
    private(set) var shownCount = 0                       // 確認用：出した回数
    private let panel = HoverPanel()
    private var dueTimer: Timer?
    private var scheduledDue: Double?
    private var strokeAt = -1000.0
    var eventsProvider: (() -> [MorningLogic.Event]?)?    // 確認用：予定の取得を差し替える（既定はカレンダー）
    var mouseOverride: CGPoint?                           // 確認用：本物のマウスの代わりに使う位置
    var autoTick = true                                   // 確認用：false なら描くたびの判定（touchTick）を止める（時刻とマウスを与えて 1 回ずつ試すため）
    var window: HoverPanel { panel }                      // 確認用：小さな吹き出しの窓
    init(app: App) { self.app = app }

    var enabled: Bool { app?.defaults.object(forKey: "hoverInfo") as? Bool ?? true }
    var visible: Bool { panel.isVisible }

    /// 頭なでが成立した（出していたら消し、しばらく出さない）
    func noteStroke(now: Double = CACurrentMediaTime()) { strokeAt = now; reset() }
    /// つかまれた・飛んだなどで、数えも吹き出しもやめる
    func cancel() { reset() }
    private func reset() {
        state = HoverPure.State()
        panel.hideNow()
        dueTimer?.invalidate(); dueTimer = nil; scheduledDue = nil
    }

    func block(now: Double) -> HoverPure.Block {
        guard let app else { return HoverPure.Block(disabled: true) }
        var b = HoverPure.Block()
        b.sharing = app.mo.sharing; b.quiet = app.quiet.holding
        b.dragging = app.view?.dragging ?? false; b.pressed = app.view?.pressed ?? false
        b.strokeRecent = now - strokeAt < HoverPure.strokeQuiet
        b.otherBubble = app.bubble.isVisible
        b.concealed = app.mo.concealed; b.disabled = !enabled
        b.flying = app.perch.inFlight                    // 投げて飛んでいる間も同じ "flight"（途中でつかまれても、窓に乗る設定を切っても、残らない）
        return b
    }

    /// マウスの位置を見て 1 回判定する（描くたび・マウスの動き・自分のタイマーから）。mouse・now・schedule は確認用
    func tick(mouse: CGPoint? = nil, now: Double = CACurrentMediaTime(), schedule: Bool = true) {
        guard let app, app.panel != nil, let scene = app.scene else { return }
        if !enabled && state == HoverPure.State() && !panel.isVisible { return }      // オフなら何もしない（数えない）
        let m = mouse ?? mouseOverride ?? NSEvent.mouseLocation, f = app.petFrame
        let k = app.petSize.height / petHeight
        let over = f.contains(m) && scene.hits(CGPoint(x: (m.x - f.minX) / k, y: (m.y - f.minY) / k))
        let (n, a) = HoverPure.step(state, .init(mouse: m, over: over, blocked: block(now: now).any, now: now))
        state = n
        switch a {
        case .show: show()
        case .hide: panel.hideNow()
        case .none: break
        }
        if schedule { scheduleDue() }
    }

    private func scheduleDue() {
        let due = HoverPure.dueTime(state)
        guard due != scheduledDue else { return }
        dueTimer?.invalidate(); dueTimer = nil; scheduledDue = due
        guard let due else { return }
        let t = Timer(fire: Date(timeIntervalSinceNow: max(0.01, due - CACurrentMediaTime())), interval: 0, repeats: false) { [weak self] _ in
            self?.scheduledDue = nil; self?.dueTimer = nil
            self?.tick()                                  // マウスが動かなくても、1 秒たったら見る
        }
        RunLoop.main.add(t, forMode: .common)
        dueTimer = t
    }

    private func show() {
        guard let app, let text = composeText() else { lastText = nil; return }   // 言うことが無ければ何も出さない
        lastText = text; shownCount += 1
        panel.show(text, near: app.petFrame)
    }

    /// 今日の記録から 1 行（次の予定はカレンダーがオンで許可済みのときだけ）
    func composeText(now: Date = Date()) -> String? {
        guard let app else { return nil }
        let day = app.stats.todayRecord
        var next: HoverPure.NextEvent?
        let events = eventsProvider?() ?? app.calendar.todaysEvents(now: now)
        if let e = events?.filter({ $0.start >= now }).min(by: { $0.start < $1.start }) {
            let f = DateFormatter(); f.dateFormat = "H:mm"; f.locale = Locale(identifier: "en_US_POSIX")
            next = .init(time: f.string(from: e.start), title: e.title)
        }
        let pomoText = HoverPure.formatPomo(
            running: app.pomodoro.running,
            paused: app.pomodoro.paused,
            isFocus: app.pomodoro.isFocus,
            barTitle: app.item?.button?.attributedTitle.string,
            menuTitle: app.pomodoro.menuTitle
        )
        let activeJob = HoverPure.firstNonEmpty([
            app.autoWatch.statusText,
            app.signals.statusText(),
            app.drop.statusText
        ])
        return HoverPure.sentence(
            workSec: day.workSec,
            pomodoro: day.pomodoro,
            keys: day.keys,
            keysOn: true,
            next: next,
            activeJob: activeJob,
            pomoText: pomoText
        )
    }
}
