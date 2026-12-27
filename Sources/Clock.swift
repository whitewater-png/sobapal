// クロックアクション（画面の部分）：右ボタンの流れ・ダイヤルの小窓・実行・キー送信・許可の案内。判定は ClockLogic.swift（純粋）
// 右ボタンを押したまま 8 方向のどれかへ動かして離すと、その方向に決めた操作が走る。動かさずに離したら、これまでの右クリックのメニュー。
import AppKit

final class ClockBox: NSObject {
    weak var app: App?
    static let key = "clockOn"
    static var fileURL: URL { DeskpetPaths.support.appendingPathComponent("clock.json") }

    private(set) var gesture = ClockGesture()
    private(set) var loaded = ClockLogic.Loaded()
    private(set) var activeSlots: [LauncherEntry?] = Array(repeating: nil, count: 8)
    private var dialStore: ClockDialPanel?
    private var dial: ClockDialPanel { if let d = dialStore { return d }; let d = ClockDialPanel(); dialStore = d; return d }     // 使うときに作る（オフのままなら作らない）
    var window: ClockDialPanel { dial }                       // 確認用：ダイヤルの小窓
    var dialCreated: Bool { dialStore != nil }                // 確認用：ダイヤルの窓を作ったか（オフのままなら作らない）
    private(set) var fired: [(dir: Int, kind: String)] = []    // 確認用：実行した方向と種類
    private(set) var permissionAsked = 0                       // 確認用：許可の説明を出した回数

    // 確認用に差し替える口（本物のキーを送らない・ダイアログで止めない）
    var trusted: () -> Bool = { ClockKeys.trusted }
    var sendKey: (ClockChord) -> Bool = { ClockKeys.post($0) }
    var explain: () -> Bool = { ClockBox.askPermission() }     // 許可を求めに行くなら true
    var requestPermission: () -> Void = { ClockKeys.prompt() }
    /// コマンドの確認の画面（クロック用の文：ここで許可しても、「よく使うもの」のメニューからは、また確認する）。確認用アプリでは差し替える
    var confirmScript: (LauncherEntry) -> Bool = { LauncherBox.askConfirm($0, fromClock: true) }
    var now: () -> Date = { Date() }                           // 確認用：時計（お知らせの間隔を測る）
    var say: ((String) -> Bool)?                               // 確認用：吹き出しの代わり（出せたら true）。nil なら本物の吹き出し
    var keyDelay: TimeInterval = 0.06                          // 右ボタンを離したあと、少し待ってからキーを送る
    /// いま前にいるアプリ（Deskpet 自身は除く）。確認の画面や許可の説明は Deskpet を前へ出すので、閉じたら、このアプリへ戻す
    var frontApp: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == getpid() ? nil : $0 } }
    var frontAppID: (() -> String?)?                          // 確認用：前面アプリの識別子の差し替え（nil なら frontApp() から取得）
    var runDeskpetAction: ((String) -> Void)?                 // 確認・統合用：Deskpet 内蔵アクション全体の差し替え
    var onKeepClipboard: (() -> Void)?                        // 統合フック（Section 1）：クリップボードをキープに追加
    var onKeepPaste: (() -> Void)?                            // 統合フック（Section 1）：最新のキープをコピー／貼り付け
    var onAIClipboard: ((String) -> Void)?                    // 統合フック（Section 3）：クリップボードの文章を AI に送る
    var restoreApp: (NSRunningApplication) -> Void = { $0.activate(options: []) }
    var selfIsFront: () -> Bool = { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }     // キーを送る直前に、前にいるのが Deskpet 自身でないか
    var fileURL: URL = ClockBox.fileURL
    private var explained = false
    private var lastPermissionNoticeAt = Date.distantPast
    private var lastBrokenNoticeAt = Date.distantPast

    init(app: App) { self.app = app; super.init() }

    var enabled: Bool { app?.defaults.bool(forKey: Self.key) ?? false }

    // MARK: 右ボタンの流れ（PetView から）
    func begin(at p: CGPoint) {
        loaded = ClockStore.read(fileURL)                       // 毎回読み直す（設定画面や手で書き換えても追従）
        let appID = frontAppID?() ?? ClockApp.id(of: frontApp())
        activeSlots = ClockLogic.resolveSlots(base: loaded.slots, appSlots: loaded.appSlots, bundleID: appID)
        // 一覧が読めない・一部読めないときは、吹き出しで一言（10 分に 1 回まで。出せたときだけ枠を使う）。
        // 注意書きは設定画面にしか出ないので、これが無いと、割り当てたのに動かないように見える。ファイルには触れない
        if let msg = ClockLogic.brokenNotice(loaded), ClockLogic.noticeDue(last: lastBrokenNoticeAt, now: now()), notice(msg) { lastBrokenNoticeAt = now() }
        dialStore?.hide()                                       // 前のダイヤルが残っていたら消す
        gesture.down(p)
        startWatch()
        app?.hover.cancel()
        app?.idle.wake()
    }

    func move(to p: CGPoint) {
        switch gesture.move(p) {
        case .showDial: dial.show(center: gesture.origin, slots: activeSlots, dir: gesture.dir, pointer: p)
        default: if gesture.phase == .dial { dial.update(dir: gesture.dir, pointer: p) }
        }
    }

    /// 離した。`.menu` のときは、呼んだ側（PetView）がメニューを出す
    @discardableResult
    func end(at p: CGPoint) -> ClockGesture.Out {
        let out = gesture.up(p)
        stopWatch()
        dialStore?.hide()
        if case .fire(let i) = out { fire(i) }
        return out
    }

    /// 離す合図が届かなかった（ほかの窓に取られたなど）。何も実行しない
    func abort() { _ = gesture.abort(); stopWatch(); dialStore?.hide() }

    /// 右ボタンを離す合図を取りこぼしたとき（ほかの窓に取られたなど）に、ダイヤルが残らないようにする、念のための見張り。
    /// ふだんは、描くたびの確認（releaseIfUp）や、動かしたときの確認が先に気づく。実測では、「止まっている間は更新を休む」の最中も、
    /// 数十〜百数十ミリ秒おきに描画が起こされるので、この見張りが先に効くとは限らない（必要だと確かめられてはいない。押している間だけ動く軽いもの）
    private var watch: Timer?
    private func startWatch() {
        watch?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.watchTick() }
        RunLoop.main.add(t, forMode: .common); watch = t
    }
    /// 見張りの 1 回分（確認用に取り出してある）。右ボタンがもう離れていれば、押している扱いとダイヤルを片づける
    func watchTick() { app?.view?.releaseIfUp() }
    private func stopWatch() { watch?.invalidate(); watch = nil }
    var watching: Bool { watch != nil }                       // 確認用：見張りのタイマーが動いているか

    // MARK: 実行
    /// 見せたのと同じ一覧（押したときに解決したもの）の、その方向を実行する。空なら何もしない
    func fire(_ i: Int) {
        guard activeSlots.indices.contains(i), let e = activeSlots[i] else { return }
        fired.append((i, e.kind)); if fired.count > 100 { fired.removeFirst(fired.count - 100) }     // 確認用の履歴。長く動かしても増え続けない
        app?.idle.wake()
        switch e.kind {
        case "key": runKey(e)
        case "deskpet": runDeskpet(e)
        case "script":
            // コマンドの確認の画面は Deskpet を前へ出す。閉じたら、前に使っていたアプリへ戻す（戻さないと、次のコピー・貼り付けが Deskpet 自身に届く）
            let front = frontApp()
            // 確認の道は「よく使うもの」と同じ（全文を見せて、1 本ずつ）。許可の記録は別の場所（clockApproved）：
            // メニューで許可したコマンドも、クロックからは、初回にもう一度確認する（クロックは手の滑りでも発火するため）
            app?.launcher.run(e, approvalKey: ClockLogic.approvedKey, confirm: confirmScript)
            if let front { restoreApp(front) }
        default: app?.launcher.run(e)                           // アプリ・フォルダ・ページ：Launcher と同じ道（許可の記録は使わない）
        }
    }

    func runKey(_ e: LauncherEntry) {          // 確認用に private にしない（送る直前の判定を直接試す）
        // 送る直前にもう一度、送ってよい組み合わせか確かめる（読み込み・画面と同じ判定）
        guard let chord = ClockKey.parse(e.target) else { notice("「\(e.name)」のキーが読めませんでした。"); return }
        guard trusted() else { needPermission(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + keyDelay) { [weak self] in
            guard let self else { return }
            // 前にいるのが Deskpet 自身（設定の画面を開いているときなど）なら、キーは Deskpet に届いてしまうので、送らない
            if self.selfIsFront() { self.notice("「\(e.name)」のキーは、Deskpet が前に出ているので送りませんでした。ほかのアプリを前に出して、もう一度どうぞ。"); return }
            if !self.sendKey(chord) { self.notice("「\(e.name)」のキーを送れませんでした（いまのキー配列で、そのキーが見つからないことがあります）。") }
        }
    }

    /// 許可が無いとき：起動してから最初の 1 回だけ説明つきで求める。そのあとは吹き出しで一言（10 分に 1 回まで）
    private func needPermission() {
        if !explained {
            explained = true; permissionAsked += 1
            // 説明を出すために Deskpet が前に出るので、閉じたら直前のアプリへ戻す（戻さないと、次のコピーが Deskpet に届いて効かない）
            let front = frontApp()
            if explain() { requestPermission() }
            if let front { restoreApp(front) }
            return
        }
        guard ClockLogic.noticeDue(last: lastPermissionNoticeAt, now: now()) else { return }
        // 吹き出しを出せたときだけ、10 分の枠を使う（邪魔しないモード中は出せないので、枠を使い切らない）
        if notice("キー操作には、macOS の「アクセシビリティ」の許可が要ります（設定の「クロックアクション」から）。") { lastPermissionNoticeAt = now() }
    }

    /// Deskpet 内蔵アクションを実行する（アクセシビリティ許可は不要）
    func runDeskpet(_ e: LauncherEntry) {
        guard ClockLogic.deskpetActionIDs.contains(e.target) else { notice("「\(e.name)」の操作は使えませんでした。"); return }
        if let runDeskpetAction { runDeskpetAction(e.target); return }
        performDeskpetAction(e.target)
    }

    func performDeskpetAction(_ target: String) {
        switch target {
        case "chat":
            app?.openChat()
        case "keep-clipboard":
            if let onKeepClipboard { onKeepClipboard(); return }
            let raw = NSPasteboard.general.string(forType: .string) ?? ""
            guard let app else { return }
            switch app.keeps.addDropped(raw) {
            case .keep: notice(app.line("keep_ok", "キープしました。"))
            case .full: notice(KeepLogic.fullMessage)
            case .tooLong: notice("長すぎてキープできませんでした（最大\(KeepLogic.textLimit)字）。")
            case .empty: notice("クリップボードに文字がありません。")
            }
        case "keep-paste":
            if let onKeepPaste { onKeepPaste(); return }
            let decoded = KeepLogic.decode(app?.defaults.data(forKey: KeepBox.key))
            guard let latest = decoded.keeps.last else { notice("キープ中のメモはありません。"); return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(latest.text, forType: .string)
            notice("最新のキープをコピーしました。")
        case "pomodoro":
            app?.togglePomodoro()
        case "memo":
            app?.askMemo()
        case "hide":
            app?.hidePet(minutes: 30)
        case "ai-clipboard":
            let text = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { notice("クリップボードに文字がありません。"); return }
            if let onAIClipboard { onAIClipboard(text); return }
            app?.openChat()
        default:
            break
        }
    }

    @discardableResult
    private func notice(_ text: String) -> Bool {
        if let say { return say(text) }
        guard let app, ClockLogic.canNotice(quiet: app.quiet.holding, locked: app.bubble.locked) else { return false }
        app.bubble.say(text, near: app.petFrame, hold: 4)
        return true
    }

    static func askPermission() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "キー操作には、アクセシビリティの許可が要ります"
        a.informativeText = """
        クロックアクションの「キー操作」は、いま使っているアプリへ ⌘C などのキーを送ります。そのために、macOS の「アクセシビリティ」の許可が要ります。

        Deskpet はキーを送るだけで、打ったキーの内容や画面の中身は読みません。送れるのは、⌘（cmd）か ⌃（ctrl）を含む組み合わせ・Return などに ⌘（cmd）・⌃（ctrl）・⌥（opt）のどれか 1 つを付けた組み合わせ・矢印や F キーなどの操作キーだけで、文字そのものは送れません。英字と数字は、いま使っているキー配列で、その文字が出るキーを探して送ります（見つからないときは送りません）。

        ただし、この許可は強いものです。許可すると、Deskpet が、ほかのアプリへキーを送れるようになります。Deskpet が壊れたり乗っ取られたりしたときは、そのぶん影響が広がります。心配なときは、許可せずに、ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください。

        「許可を求める」を押すと、macOS の案内が出ます。許可は、システム設定の「プライバシーとセキュリティ」→「アクセシビリティ」でいつでも外せます。許可しなくても、アプリ・フォルダ・ページ・コマンドの操作は使えます。
        """
        a.addButton(withTitle: "許可を求める"); a.addButton(withTitle: "あとで")
        return a.runModal() == .alertFirstButtonReturn
    }

    // MARK: メニュー
    func fillMenu(_ menu: NSMenu) {
        // 押すと設定の画面が開くだけ（オン・オフは切り替えない）。✓ を付けると、押すと切り替わる項目に見えるので、付けない
        let it = menu.addItem(withTitle: "クロックアクションを設定…", action: #selector(openSettings), keyEquivalent: "")
        it.target = self
    }
    @objc func openSettings() { app?.studio.show(page: .clock) }
}

// MARK: ダイヤルの小窓（クリックは下へ通す・フォーカスを奪わない）
final class ClockDialPanel: NSPanel {
    static let size: CGFloat = 760        // 画面のはしでラベルをずらしても入る大きさ（透明で、クリックは通す）
    let dialView = ClockDialView()
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)        // キャラの上
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = dialView
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// macOS は、窓が画面の外（メニューバーの上など）へはみ出すと内側へ動かす。ダイヤルは押した位置が中心でなければならないので、動かさない
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func show(center: CGPoint, slots: [LauncherEntry?], dir: Int?, pointer: CGPoint) {
        let s = Self.size
        setFrame(NSRect(x: center.x - s / 2, y: center.y - s / 2, width: s, height: s), display: false)
        dialView.screen = (NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(center) } ?? NSScreen.main)?.frame ?? .zero      // Dock・メニューバーの上にも重ねてよい（一時的に出るだけ。外すと、ラベルが本来の方向から離れる）
        dialView.slots = slots; dialView.dir = dir; dialView.pointer = pointer; dialView.center = center
        // 画面のはしでは、はしの外へ向かう方向へは動かせない（マウスがはしで止まる）。ほかの画面へ続く方向は動かせる
        let frames = NSScreen.screens.map { $0.frame.insetBy(dx: 1, dy: 1) }
        dialView.reachable = (0..<8).map { i in
            let p = ClockDialView.point(center, deg: Double(i) * 45, r: ClockLogic.deadRadius + 2)
            return frames.isEmpty || frames.contains { $0.contains(p) }
        }
        dialView.needsDisplay = true
        alphaValue = 1
        orderFrontRegardless()
    }
    func update(dir: Int?, pointer: CGPoint) {
        guard isVisible else { return }
        dialView.dir = dir; dialView.pointer = pointer; dialView.needsDisplay = true
    }
    func hide() { if isVisible { orderOut(nil) } }
}

/// 8 つのくさびと名前のラベル。中央の小さな円（取り消し）・向きの強調・マウスへ伸びる線を描く
final class ClockDialView: NSView {
    var slots: [LauncherEntry?] = Array(repeating: nil, count: 8)
    var dir: Int?
    var pointer = CGPoint.zero            // 画面座標
    var center = CGPoint.zero             // ダイヤルの中心（押した位置。画面座標）
    var reachable = Array(repeating: true, count: 8)   // その方向へマウスを動かせるか（画面のはしの外へ向かう方向は動かせない）
    var screen = CGRect.zero              // ラベルを収める範囲（押した位置のある画面全体。画面のはしで欠けないように）
    static let ringR: CGFloat = ClockLogic.ringRadius, labelR: CGFloat = 94

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }

    /// ダイヤルの中心（この view の座標）。窓の位置から決めず、押した位置から決める（窓が動かされても、中心はずれない）
    private var c: CGPoint {
        guard let o = window?.frame.origin else { return CGPoint(x: bounds.midX, y: bounds.midY) }
        return CGPoint(x: center.x - o.x, y: center.y - o.y)
    }

    /// 真上から時計回りに deg 度、中心から r の点
    static func point(_ c: CGPoint, deg: Double, r: CGFloat) -> CGPoint {
        let a = deg * .pi / 180
        return CGPoint(x: c.x + r * CGFloat(sin(a)), y: c.y + r * CGFloat(cos(a)))
    }

    private func wedge(_ c: CGPoint, _ i: Int) -> NSBezierPath {
        let m = 90.0 - Double(i) * 45.0                                   // 数学の角度（右が 0、反時計回り）
        let p = NSBezierPath()
        p.appendArc(withCenter: c, radius: Self.ringR, startAngle: CGFloat(m + 22.5), endAngle: CGFloat(m - 22.5), clockwise: true)
        p.appendArc(withCenter: c, radius: ClockLogic.deadRadius, startAngle: CGFloat(m - 22.5), endAngle: CGFloat(m + 22.5), clockwise: false)
        p.close()
        return p
    }

    override func draw(_ dirtyRect: NSRect) {
        let c = self.c
        let accent = NSColor.controlAccentColor
        // 円盤
        let disc = NSBezierPath(ovalIn: NSRect(x: c.x - Self.ringR, y: c.y - Self.ringR, width: Self.ringR * 2, height: Self.ringR * 2))
        NSColor.black.withAlphaComponent(0.60).setFill(); disc.fill()
        NSColor.white.withAlphaComponent(0.28).setStroke(); disc.lineWidth = 1; disc.stroke()
        // 選んでいる向き
        if let d = dir, slots.indices.contains(d) { accent.withAlphaComponent(slots[d] == nil ? 0.18 : 0.62).setFill(); wedge(c, d).fill() }
        // 境目の線
        NSColor.white.withAlphaComponent(0.16).setStroke()
        for i in 0..<8 {
            let line = NSBezierPath(); line.lineWidth = 1
            line.move(to: Self.point(c, deg: Double(i) * 45 + 22.5, r: ClockLogic.deadRadius)); line.line(to: Self.point(c, deg: Double(i) * 45 + 22.5, r: Self.ringR)); line.stroke()
        }
        // 中央の円（ここで離すと取り消し）
        let dead = NSBezierPath(ovalIn: NSRect(x: c.x - ClockLogic.deadRadius, y: c.y - ClockLogic.deadRadius, width: ClockLogic.deadRadius * 2, height: ClockLogic.deadRadius * 2))
        NSColor.white.withAlphaComponent(dir == nil ? 0.30 : 0.14).setFill(); dead.fill()
        NSColor.white.withAlphaComponent(0.5).setStroke(); dead.lineWidth = 1; dead.stroke()
        // マウスへ伸びる線
        if let o = window?.frame.origin {
            var v = CGPoint(x: pointer.x - o.x - c.x, y: pointer.y - o.y - c.y)
            let len = hypot(v.x, v.y)
            if len > 1 {
                let k = min(len, Self.ringR) / len; v = CGPoint(x: v.x * k, y: v.y * k)
                let rub = NSBezierPath(); rub.lineWidth = 2.5; rub.lineCapStyle = .round
                rub.move(to: c); rub.line(to: CGPoint(x: c.x + v.x, y: c.y + v.y))
                (dir == nil ? NSColor.white.withAlphaComponent(0.5) : accent).setStroke(); rub.stroke()
            }
        }
        // ラベル
        let shift = labelShift()
        for i in 0..<8 where reachable[i] { drawLabel(i, shift: shift) }
    }

    /// ラベルの枠（ずらす前。この view の座標）。太字の幅で決めるので、選んでも大きさが変わらない
    private func rawLabelRect(_ i: Int) -> CGRect {
        let c = self.c
        let text = slots.indices.contains(i) ? (slots[i]?.name ?? "—") : "—"
        let w = max(26, ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold)]).width) + 18), h: CGFloat = 22
        let p = Self.point(c, deg: Double(i) * 45, r: Self.labelR)
        return CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h)
    }

    /// ラベルを画面の内側に収めるためにずらす量。動かせる方向のラベルを、同じだけ一緒にずらす
    /// （1 つずつ寄せると、寄せ先が同じ場所に集まって重なる）。画面の中ほどでは 0
    func labelShift() -> CGPoint {
        guard let o = window?.frame.origin, !screen.isEmpty else { return .zero }
        var u = CGRect.null
        for i in 0..<8 where reachable[i] { u = u.union(rawLabelRect(i)) }
        guard !u.isNull else { return .zero }
        u = u.offsetBy(dx: o.x, dy: o.y)
        var dx: CGFloat = 0, dy: CGFloat = 0
        if u.minX < screen.minX + 4 { dx = screen.minX + 4 - u.minX } else if u.maxX > screen.maxX - 4 { dx = screen.maxX - 4 - u.maxX }
        if u.minY < screen.minY + 4 { dy = screen.minY + 4 - u.minY } else if u.maxY > screen.maxY - 4 { dy = screen.maxY - 4 - u.maxY }
        return CGPoint(x: dx, y: dy)
    }

    /// ラベルの枠（この view の座標。画面の内側に収まるようにずらしてある）。動かせない方向は nil（出さない）
    func labelRect(_ i: Int) -> CGRect? {
        guard reachable[i] else { return nil }
        let k = labelShift(); return rawLabelRect(i).offsetBy(dx: k.x, dy: k.y)
    }

    private func drawLabel(_ i: Int, shift: CGPoint) {
        let slot = slots.indices.contains(i) ? slots[i] : nil
        let text = slot?.name ?? "—"
        let on = dir == i && slot != nil
        let font = NSFont.systemFont(ofSize: 12, weight: on ? .bold : .semibold)
        let color: NSColor = slot == nil ? NSColor.white.withAlphaComponent(0.45) : (on ? .white : NSColor.black.withAlphaComponent(0.85))
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attrs)
        let r = rawLabelRect(i).offsetBy(dx: shift.x, dy: shift.y)
        let pill = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        (on ? NSColor.controlAccentColor : (slot == nil ? NSColor.white.withAlphaComponent(0.10) : NSColor.white.withAlphaComponent(0.92))).setFill(); pill.fill()
        (text as NSString).draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
    }
}
