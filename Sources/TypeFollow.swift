// 入力欄のそばへ行く（docs/TYPE_FOLLOW.md・計画は docs/TYPE_FOLLOW_PLAN.md）。設定 typeFollow（既定オフ）
// 文字を打ち始めると、フォーカスのある入力位置（キャレット）の右下、または入力欄の横へ寄り、30 秒打たなければ元の場所へ戻る（typeFollowBack、既定オン。カーソル追従オン中はその場に残る）。
// 「打っている」は OS のキーを押した回数の差だけで決める（何を打ったかは読まない。キーの横取りもしない）。
// 入力欄の位置は、アクセシビリティで読む。読む属性は TypeFollowLogic.axAllowed の中だけ（欄の中の文字は読まない）。
// 許可はこの機能では求めない。クロックアクションの「キー操作」で許可してあるとき（ClockKeys.trusted）だけ読む。
// 入力欄の位置・種類・アプリの名前は、記録・保存・吹き出しに出さない。
import AppKit
import Carbon.HIToolbox                        // IsSecureEventInputEnabled（パスワード欄などで、入力が守られている最中か）

// PURE-BEGIN
enum TypeFollowLogic {
    // 数はここだけ（実機で見て直す）
    static let tick = 0.5                     // 見張りの間隔（秒）
    static let typingWindow = 2.0             // この秒数のあいだに
    static let typingKeys = 3                 // これだけ押したら「打っている」
    static let moveGap = 1.2                  // 動くのは、この秒数に 1 回まで
    static let farEnough: CGFloat = 90        // 同じ欄では、これより離れたときだけ動く
    static let backAfter = 30.0               // 最後に打ってから、この秒数で戻る
    static let placedSlack: CGFloat = 2       // 置いた場所から、これより動いていたら、ほかの何かが動かした
    static let gap: CGFloat = 16              // 入力欄の外の横に置くときの間隔
    static let caretRightGap: CGFloat = 44    // 打つ位置の右下に置くときの横間隔（変換候補や入力文字と重なりにくくする）
    static let caretBelowGap: CGFloat = 24    // 打つ位置の右下に置くときの縦間隔
    static let caretGap: CGFloat = 40         // 後方互換用の間隔定数
    static let caretMax: CGFloat = 200        // 打つ位置の四角が、これより大きければ使わない
    static let caretSlack: CGFloat = 40       // 打つ位置の四角は、欄をこれだけ広げた範囲に入るときだけ使う
    static let flightTime = 0.65              // 跳ぶ時間
    static let arc: CGFloat = 72              // 跳ぶ高さ

    /// アクセシビリティの名前で、ソースに書いてよいものの全部（tools/test_type_follow.swift が Sources 全体を見張る）。
    /// 欄の中の文字を返す属性（値・選んだ文字・範囲の文字など）は入れない
    static let axAllowed: Set<String> = [
        "AXFocusedUIElement", "AXRole", "AXSubrole", "AXPosition", "AXSize", "AXSelectedTextRange", "AXBoundsForRange",
        "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXSecureTextField",
        "AXTrustedCheckOptionPrompt",          // クロックアクションの許可の案内（ClockLogic.swift）
    ]
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]
    static let searchSubrole = "AXSearchField", secureSubrole = "AXSecureTextField"

    /// 使う欄か。パスワードの欄は使わない。役割が文字の欄か、下位の役割が検索欄のときだけ
    static func eligible(role: String?, subrole: String?) -> Bool {
        if subrole == secureSubrole { return false }
        if let role, textRoles.contains(role) { return true }
        return subrole == searchSubrole
    }

    /// 打つ位置の四角が使えるか。有限・幅と高さが 0〜caretMax（高さは 0 より大きい）・欄を少し広げた範囲の中
    static func usableCaret(_ c: CGRect?, field f: CGRect) -> CGRect? {
        guard let c, c.origin.x.isFinite, c.origin.y.isFinite, c.width.isFinite, c.height.isFinite,
              c.width >= 0, c.width <= caretMax, c.height > 0, c.height <= caretMax,
              f.insetBy(dx: -caretSlack, dy: -caretSlack).contains(CGPoint(x: c.midX, y: c.midY)) else { return nil }
        return c
    }

    /// 置き場所（キャラの左下）。
    /// 打つ位置（キャレット）が取れるときは、キャレットの右下 → 右横（上寄せ）→ 左下 → 左横（上寄せ）を優先する（操作・文字読みの邪魔にならない位置）。
    /// 取れないとき（またはキャレット基準で入らないとき）は、入力欄の右横 → 左横。どれも入らなければ nil
    static func target(field f: CGRect, caret c: CGRect?, size s: CGSize, visible v: CGRect) -> CGPoint? {
        guard f.width > 0, f.height > 0, s.width > 0, s.height > 0, v.width >= s.width, v.height >= s.height else { return nil }
        func fits(_ p: CGPoint) -> Bool {
            p.x >= v.minX && p.x + s.width <= v.maxX && p.y >= v.minY && p.y + s.height <= v.maxY
        }
        if let c {
            let belowY = c.minY - caretBelowGap - s.height
            let sideY = min(max(c.minY, v.minY), v.maxY - s.height)
            let caretCandidates: [CGPoint] = [
                CGPoint(x: c.maxX + caretRightGap, y: belowY),           // 1. キャレットの右下
                CGPoint(x: c.maxX + caretRightGap, y: sideY),            // 2. 下端で入らないときは右横（上寄せ）
                CGPoint(x: c.minX - caretRightGap - s.width, y: belowY), // 3. 右端で入らないときは左下
                CGPoint(x: c.minX - caretRightGap - s.width, y: sideY),  // 4. 右下隅では左横（上寄せ）
            ]
            for p in caretCandidates where fits(p) { return p }
        }
        let y = min(max(c?.minY ?? f.minY, v.minY), v.maxY - s.height)
        let right = CGPoint(x: f.maxX + gap, y: y)
        if fits(right) { return right }
        let left = CGPoint(x: f.minX - gap - s.width, y: y)
        if fits(left) { return left }
        return nil
    }

    /// 文字を打つ位置の番号（範囲の終わり）。ほかのアプリが返す数なので、負・足して溢れるときは nil（落ちないように）
    static func caretIndex(location: Int, length: Int) -> Int? {
        guard location >= 0, length >= 0 else { return nil }
        let (sum, over) = location.addingReportingOverflow(length)
        return over ? nil : sum
    }

    /// 同じ欄か（位置と大きさが 1pt 以内）
    static func sameField(_ a: CGRect?, _ b: CGRect) -> Bool {
        guard let a else { return false }
        return abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    /// 動くか。前に動いてから moveGap 秒より後で、欄が変わったか、次の置き場所が farEnough より遠い
    static func shouldMove(now: Double, lastMove: Double, sameField: Bool, current: CGPoint, target: CGPoint) -> Bool {
        guard now - lastMove >= moveGap else { return false }
        return !sameField || hypot(target.x - current.x, target.y - current.y) > farEnough
    }

    /// 戻るか（戻る設定がオンで、最後に打ってから backAfter 秒以上）
    static func shouldReturn(now: Double, lastTyped: Double, backOn: Bool) -> Bool { backOn && now - lastTyped >= backAfter }

    /// 置いた場所のままか（ほかの何かが動かしていない）
    static func stillPlaced(_ current: CGPoint, _ placed: CGPoint) -> Bool { hypot(current.x - placed.x, current.y - placed.y) <= placedSlack }

    /// 保存する場所。そばにいる間（置いた場所のまま）と、この機能で跳んでいる最中は、戻る先（home）を保存する
    static func saveOrigin(current: CGPoint, home: CGPoint?, placed: CGPoint?, flying: Bool) -> CGPoint {
        guard let home else { return current }
        if flying { return home }
        if let placed, stillPlaced(current, placed) { return home }
        return current
    }

    /// 非表示中かつ元の場所（home == nil）なら、キー回数取得と入力判定を省く
    static func shouldSkipConcealed(concealed: Bool, hasHome: Bool) -> Bool { concealed && !hasHome }

    /// 「打っている」を、キーを押した回数（OS の通し番号）の差から決める。typingWindow 秒に typingKeys 回以上
    struct TypingMeter {
        private var prev: UInt32?
        private var recent: [(t: Double, n: Int)] = []
        mutating func reset() { prev = nil; recent = [] }
        /// いまの回数を入れる。打っているなら true。初回・回数が戻った（ログアウトなど）ときは 0 として数える
        mutating func feed(t: Double, count: UInt32) -> Bool {
            if let p = prev, count >= p { let d = Int(count - p); if d > 0 { recent.append((t, d)) } }
            prev = count
            recent.removeAll { t - $0.t >= TypeFollowLogic.typingWindow }
            return recent.reduce(0) { $0 + $1.n } >= TypeFollowLogic.typingKeys
        }
    }
}
// PURE-END

/// アクセシビリティで読んだ結果（座標は AX のまま：主画面の左上が原点・下向き）
struct TypeFollowFocus { let pid: pid_t; let frame: CGRect; let caret: CGRect? }
enum TypeFollowRead { case none, secure, focus(TypeFollowFocus) }

/// 読み取り。TypeFollowLogic.axAllowed の名前だけを使う。主スレッド以外（専用のキュー）から呼ぶ
enum TypeFollowAX {
    static let timeout: Float = 0.25

    static func read() -> TypeFollowRead {
        if IsSecureEventInputEnabled() { return .secure }                 // パスワード欄・セキュアキーボード入力の最中は、何も読まない
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, timeout)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(sys, "AXFocusedUIElement" as CFString, &raw) == .success, let r = raw,
              CFGetTypeID(r) == AXUIElementGetTypeID() else { return .none }
        let el = r as! AXUIElement
        AXUIElementSetMessagingTimeout(el, timeout)
        var pid: pid_t = 0
        guard AXUIElementGetPid(el, &pid) == .success else { return .none }
        // 先に下位の役割だけを読む。パスワード欄なら、ほかは読まない。読み取りの失敗（値なし以外）は「動かない」
        guard case .value(let subrole) = string(el, "AXSubrole") else { return .none }
        if subrole == TypeFollowLogic.secureSubrole { return .secure }
        guard case .value(let role) = string(el, "AXRole"), TypeFollowLogic.eligible(role: role, subrole: subrole) else { return .none }
        guard let pv = axValue(el, "AXPosition"), let sv = axValue(el, "AXSize") else { return .none }
        var pos = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(pv, .cgPoint, &pos), AXValueGetValue(sv, .cgSize, &size) else { return .none }
        return .focus(TypeFollowFocus(pid: pid, frame: CGRect(origin: pos, size: size), caret: caret(el)))
    }

    /// 文字列の属性（役割の名前）。値なし・その属性が無いは value(nil)、それ以外の失敗は failed
    private enum Str { case value(String?), failed }
    private static func string(_ el: AXUIElement, _ name: String) -> Str {
        var raw: CFTypeRef?
        let e = AXUIElementCopyAttributeValue(el, name as CFString, &raw)
        if e == .noValue || e == .attributeUnsupported { return .value(nil) }
        guard e == .success, let r = raw, CFGetTypeID(r) == CFStringGetTypeID() else { return .failed }
        return .value((r as! CFString) as String)
    }

    /// 位置・大きさ・範囲の番号（AXValue）
    private static func axValue(_ el: AXUIElement, _ name: String) -> AXValue? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &raw) == .success, let r = raw,
              CFGetTypeID(r) == AXValueGetTypeID() else { return nil }
        return (r as! AXValue)
    }

    /// 文字を打つ位置の四角。範囲は番号だけを読み、長さ 0 の範囲（選んでいれば、その終わり）の四角だけを求める
    private static func caret(_ el: AXUIElement) -> CGRect? {
        guard let rv = axValue(el, "AXSelectedTextRange") else { return nil }
        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rv, .cfRange, &range), let end = TypeFollowLogic.caretIndex(location: range.location, length: range.length) else { return nil }
        range = CFRange(location: end, length: 0)
        guard let arg = AXValueCreate(.cfRange, &range) else { return nil }
        var raw: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(el, "AXBoundsForRange" as CFString, arg, &raw) == .success, let r = raw,
              CFGetTypeID(r) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(r as! AXValue, .cgRect, &rect) ? rect : nil
    }
}

final class TypeFollowBox {
    weak var app: App?
    static let key = "typeFollow", backKey = "typeFollowBack"
    init(app: App) { self.app = app }

    var enabled: Bool { app?.defaults.object(forKey: Self.key) as? Bool ?? false }
    var backOn: Bool { app?.defaults.object(forKey: Self.backKey) as? Bool ?? true }

    // 確認用に差し替える口（本物の入力欄・本物の回数・本物の時計を使わない）
    var trusted: () -> Bool = { ClockKeys.trusted }
    var counter: () -> UInt32 = { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }
    var reader: () -> TypeFollowRead = { TypeFollowAX.read() }
    var secureInput: () -> Bool = { IsSecureEventInputEnabled() }   // 読み終わって動く直前にも、もう一度確かめる（読んでいる間にパスワード欄へ移ったとき）
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    var selfPid: pid_t = getpid()
    var mainHeight: () -> CGFloat? = { NSScreen.screens.first?.frame.height }

    struct Home { let origin: CGPoint; let perched: Bool }
    private(set) var home: Home?
    private(set) var placed: CGPoint?
    private(set) var reads = 0, handled = 0, moves = 0, returns = 0   // 確認用の回数（位置や欄の中身は残さない）
    private(set) var skipped = ""                                     // 確認用：最後に動かなかった理由の名前だけ（位置や欄の中身は残さない）
    private var meter = TypeFollowLogic.TypingMeter()
    private var lastTyped = -Double.infinity, lastMove = -Double.infinity
    private var lastField: CGRect?
    private var reading = false
    private let queue = DispatchQueue(label: "jp.ryo.deskpet.typefollow")
    private var timer: Timer?

    var flying: Bool { app?.isAnimating("typefollow") ?? false }
    /// そばにいる・跳んでいる最中（散歩と窓のふちへの飛び乗りを休む）
    var holding: Bool { home != nil || flying }
    /// 直近 seconds 秒以内にタイピングを検知しているか（カーソル追従との連携用）
    func recentlyTyped(within seconds: Double) -> Bool { enabled && (now() - lastTyped) < seconds }
    /// カーソル追従へ引き継ぐとき：戻る先を忘れてその流れに任せる
    func handOffToCursor() { forget() }

    func start() {
        timer?.invalidate()
        timer = app?.every(TypeFollowLogic.tick) { [weak self] in self?.tick() }
        timer?.tolerance = 0.3
    }
    /// 見張りを止める（確認用：確かめる側が tick を直接呼ぶとき、本物の 1 秒の見張りと混ざらないように）
    func stop() { timer?.invalidate(); timer = nil }

    /// ほかの動き（呼ぶ・歩く・画面を移る）が始まるとき：この機能の跳びを止める（同じ位置を 2 つの動きで書き合わない）。
    /// ほかの動きが動かすので、戻る先はすぐ忘れる。読みかけの結果も捨てる（呼んだのに入力欄へ戻されないように）
    func cancelFlight() {
        epoch &+= 1
        guard flying, let app else { return }
        app.cancelAnimation("typefollow"); app.scene.airHeight = 0
        let o = app.petOrigin
        app.movePet(to: CGPoint(x: o.x, y: o.y - arcNow))             // 放物線の持ち上げ分を下ろす（空中の高さのまま歩かない）
        arcNow = 0
        app.scene.play(app.scene.rest)                         // 跳ぶ姿のまま残さない
        forget()
    }
    private var epoch = 0                                      // cancelFlight の回数（読みかけの結果を捨てる印）
    private var arcNow: CGFloat = 0                            // いまの跳びの持ち上げ分（途中で止めたとき下ろす）

    /// savePosition から：保存する場所
    func originToSave(current: CGPoint) -> CGPoint {
        TypeFollowLogic.saveOrigin(current: current, home: home?.origin, placed: placed, flying: flying)
    }

    /// 1 秒ごと（確認用に直接呼べる）
    func tick() {
        guard let app else { return }
        skipped = ""
        // ほかの何か（つかむ・投げる・ひょっこり・呼ぶ・画面の構成）が動かしたら、戻る先を捨てる（その場がリョウさんの場所）
        if home != nil, !flying, let p = placed, !TypeFollowLogic.stillPlaced(app.petOrigin, p) { forget() }
        guard enabled else {
            meter.reset()
            if home != nil, !flying { if backOn { returnHome() } else { forget(); app.savePosition() } }
            return
        }
        if TypeFollowLogic.shouldSkipConcealed(concealed: app.mo.concealed, hasHome: home != nil) {
            meter.reset()
            skipped = "gate:concealed"
            return
        }
        let t = now()
        if let snap = app.meltypeBridge.freshCaretSnapshot(now: t), snap.typing || snap.composing {
            lastTyped = t
            if let g = closedGate() { skipped = "gate:" + g; return }
            handleMeltypeCaret(snap, now: t)
            return
        }
        if meter.feed(t: t, count: counter()) { lastTyped = t }
        if home != nil, !flying, t - lastTyped >= TypeFollowLogic.backAfter {
            if TypeFollowLogic.shouldReturn(now: t, lastTyped: lastTyped, backOn: backOn && !app.cursorFollow.enabled) { returnHome() } else { forget(); app.savePosition() }
            return
        }
        guard t - lastTyped < TypeFollowLogic.tick + 0.5 else { return }
        guard !reading else { skipped = "reading"; return }
        if let g = closedGate() { skipped = "gate:" + g; return }
        guard trusted() else { skipped = "permission"; return }   // 許可が無ければ読まない（戻るのは上で続ける）
        reading = true; reads += 1
        let read = reader, started = epoch
        queue.async { [weak self] in
            let r = read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                if self.epoch != started { self.handled += 1; self.skipped = "cancelled"; return }   // 読んでいる間に、ほかの動きが始まった
                self.handle(r)
            }
        }
    }

    /// 新しく動き出してよいか（既存の機能と同じ門）
    func gatesOpen() -> Bool { closedGate() == nil }
    /// 閉じている門の名前（確認用。開いていれば nil）
    func closedGate() -> String? {
        guard let app, let view = app.view, let scene = app.scene else { return "app" }
        let m = scene.motion
        if view.dragging || view.pressed || view.rightPressed { return "pressed" }
        if app.mo.concealed { return "concealed" }
        if app.quiet.holding { return "quiet" }
        if app.mo.reduced { return "reduced" }
        if scene.sleeping { return "sleeping" }
        if scene.rest != .idle || !(m == .idle || m.walking) { return "motion" }
        if app.perch.inFlight { return "flight" }
        if app.peek.waiting { return "peek" }
        if flying { return "flying" }
        return nil
    }

    /// Meltype IMK から直接届いたキャレット座標・障害物矩形を使って追従する（権限不要・Chrome/Electron 対応）。
    func notifyMeltypeCaret(_ snap: MeltypeCaretSnapshot) {
        guard let app, enabled else { return }
        if TypeFollowLogic.shouldSkipConcealed(concealed: app.mo.concealed, hasHome: home != nil) { return }
        let t = now()
        lastTyped = t
        if closedGate() != nil { return }
        handleMeltypeCaret(snap, now: t)
    }

    private func handleMeltypeCaret(_ snap: MeltypeCaretSnapshot, now t: Double) {
        guard let app, enabled, !secureInput(), gatesOpen(), let caret = snap.rect else { return }
        let center = CGPoint(x: caret.midX, y: caret.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? app.petScreen else { return }
        // IMK は画面座標（Cocoa 原点）でキャレット行矩形を返す。障害物（候補バー・格子・意味・ヒント）を避けて最適位置へ配置する
        let syntheticField = caret.insetBy(dx: -40, dy: -8)
        guard let dest = MeltypeBridgeGeometry.bestTarget(
            field: syntheticField,
            caret: caret,
            size: app.petSize,
            visible: screen.visibleFrame,
            obstacles: snap.obstacles
        ) else { skipped = "noRoom"; return }
        let same = TypeFollowLogic.sameField(lastField, syntheticField)
        lastField = syntheticField
        guard TypeFollowLogic.shouldMove(now: t, lastMove: lastMove, sameField: same, current: app.petOrigin, target: dest) else { skipped = "notFar"; return }
        skipped = ""
        if home == nil { home = Home(origin: app.petOrigin, perched: app.perch.perched) }
        app.cursorFollow.cancel(resetAnchor: false)
        if app.strolling { app.stopStroll() }
        app.perch.detach()
        lastMove = t; moves += 1
        jump(to: dest) { [weak app] in
            app?.cursorFollow.setAnchor()
        }
    }

    private func handle(_ r: TypeFollowRead) {
        handled += 1
        guard let app, enabled, case .focus(let f) = r else { skipped = "notField"; return }
        guard f.pid != selfPid else { skipped = "self"; return }
        guard !secureInput(), trusted() else { skipped = "late"; return }        // 読んでいる間にパスワード欄へ移った・許可が外れた
        guard gatesOpen() else { skipped = "gates"; return }
        guard let mh = mainHeight() else { skipped = "screen"; return }
        let field = PerchGeo.cocoa(fromCG: f.frame, mainHeight: mh)
        let caret = TypeFollowLogic.usableCaret(f.caret.map { PerchGeo.cocoa(fromCG: $0, mainHeight: mh) }, field: field)
        let center = CGPoint(x: field.midX, y: field.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? app.petScreen,
              let dest = TypeFollowLogic.target(field: field, caret: caret, size: app.petSize, visible: screen.visibleFrame) else { skipped = "noRoom"; return }
        let same = TypeFollowLogic.sameField(lastField, field)
        lastField = field
        let t = now()
        guard TypeFollowLogic.shouldMove(now: t, lastMove: lastMove, sameField: same, current: app.petOrigin, target: dest) else { skipped = "notFar"; return }
        skipped = ""
        if home == nil { home = Home(origin: app.petOrigin, perched: app.perch.perched) }
        app.cursorFollow.cancel(resetAnchor: false)            // カーソル追従と位置を書き合わないように止める
        if app.strolling { app.stopStroll() }
        app.perch.detach()                                     // 窓のふちに乗っていたら、落とさずに乗るのをやめる
        lastMove = t; moves += 1
        jump(to: dest) { [weak app] in
            app?.cursorFollow.setAnchor()                      // 着地時のマウス位置を基準にして、入力中は勝手に離れないようにする
        }
    }

    private func returnHome() {
        guard let app, let h = home, let view = app.view, !view.dragging, !view.pressed, !app.perch.inFlight else { return }
        var dest = h.origin
        let f = CGRect(origin: dest, size: app.petSize)
        if !NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(f) }) {
            dest = app.restoredOrigin(default: NSScreen.screens.first)          // 画面の構成が変わって、戻る先が画面の外
            let g = CGRect(origin: dest, size: app.petSize)
            if !NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(g) }), let s = NSScreen.screens.first?.visibleFrame {
                dest = MotionPure.homeOrigin(visible: s, size: app.petSize)
            }
        }
        returns += 1
        jump(to: dest) { [weak self] in
            guard let self, let app = self.app else { return }
            self.forget()
            app.savePosition()
            if h.perched { app.perch.reattachOrFall() }
        }
    }

    private func forget() { home = nil; placed = nil; lastField = nil }

    /// 放物線で跳ぶ（窓のふちへ跳ぶのと同じ形）。つかまれたら、そこでやめる
    private func jump(to end: CGPoint, done: (() -> Void)?) {
        guard let app else { return }
        placed = end                                           // 飛び始めた時点で、置いた場所は目的地
        let start = app.petOrigin, dur = TypeFollowLogic.flightTime
        if app.mo.reduced {                                    // 戻る途中で「じっとしている」になったときなど：跳ばずに置く
            app.movePet(to: end); done?(); return
        }
        app.scene.play(.jumping)
        app.animate("typefollow", duration: dur, step: { [weak self, weak app] k in
            guard let self, let app else { return }
            if app.view.dragging { app.cancelAnimation("typefollow"); app.scene.airHeight = 0; self.arcNow = 0; return }   // つかまれた：やめる（done は呼ばない。位置はつかんだ手が決める）
            let e = CGFloat(k * k * (3 - 2 * k)), kk = CGFloat(k)
            let arc = TypeFollowLogic.arc * 4 * kk * (1 - kk)
            app.movePet(to: CGPoint(x: start.x + (end.x - start.x) * e, y: start.y + (end.y - start.y) * kk + arc))
            app.scene.airHeight = arc; self.arcNow = arc
        }, done: { [weak self, weak app] in
            guard let app else { return }
            self?.arcNow = 0
            app.scene.airHeight = 0
            app.scene.play(.jumping, loops: 1)
            app.scene.squash(0.12)
            done?()
        })
    }
}
