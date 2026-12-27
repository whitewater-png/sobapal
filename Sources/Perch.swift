// 窓のふちに乗る（Perch）
// 窓の位置は CGWindowListCopyWindowInfo で読む（画面収録などの権限は不要。窓の名前は読まない）。
// 純粋な計算（座標変換・見えている上辺・吸着・散歩の範囲）は PerchGeo にまとめて、単体で確かめられるようにしてある。
import AppKit

// PURE-BEGIN
enum PerchGeo {
    /// CG の座標（左上原点・y 下向き・メインスクリーン基準）→ Cocoa（左下原点）
    static func cocoa(fromCG cg: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: cg.minX, y: mainHeight - cg.maxY, width: cg.width, height: cg.height)
    }

    /// 窓の上辺のうち、手前の窓に隠れていない x の区間（最長のもの）。
    /// 上辺の少し下（3pt）から、キャラが座る少し上（sit pt）までのどこかが手前の窓に重なる所は除く
    static func visibleSpan(top: CGRect, front: [CGRect], sit: CGFloat = 40) -> ClosedRange<CGFloat>? {
        let y1 = top.maxY - 3, y2 = top.maxY + sit
        let blocks = front
            .filter { $0.minY < y2 && $0.maxY > y1 && $0.maxX > top.minX && $0.minX < top.maxX }
            .map { ($0.minX, $0.maxX) }
            .sorted { $0.0 < $1.0 }
        var best: ClosedRange<CGFloat>?
        var cursor = top.minX
        func take(_ lo: CGFloat, _ hi: CGFloat) {
            guard hi > lo else { return }
            if best == nil || hi - lo > best!.upperBound - best!.lowerBound { best = lo...hi }
        }
        for b in blocks {
            take(cursor, min(b.0, top.maxX))
            cursor = max(cursor, b.1)
        }
        take(cursor, top.maxX)
        return best
    }

    /// 落とした位置で乗れる窓（手前優先）。足が上辺から tol 以内で、中心 x が見えている区間にある窓の番号
    static func snapIndex(feetY: CGFloat, centerX: CGFloat, tops: [(y: CGFloat, span: ClosedRange<CGFloat>?)],
                          tol: CGFloat = 24) -> Int? {
        for (i, t) in tops.enumerated() {
            guard let s = t.span, abs(feetY - t.y) <= tol, s.contains(centerX) else { continue }
            return i
        }
        return nil
    }

    /// 乗っている間の散歩の範囲（窓の上からはみ出しすぎない）と default の共通部分。空なら default
    static func strollRange(default r: ClosedRange<CGFloat>, winMinX: CGFloat, winMaxX: CGFloat,
                            width: CGFloat) -> ClosedRange<CGFloat> {
        let lo = max(r.lowerBound, winMinX - width * 0.3)
        let hi = min(r.upperBound, winMaxX - width * 0.7)
        return lo <= hi ? lo...hi : r
    }

    /// 飛び乗る着地の中心 x。いまの中心を区間の内側へ押し込み、jitter だけずらして、また内側へ収める
    static func landingCenter(current: CGFloat, span: ClosedRange<CGFloat>, width: CGFloat, jitter: CGFloat) -> CGFloat {
        let lo = span.lowerBound + width / 2, hi = span.upperBound - width / 2
        guard lo <= hi else { return (span.lowerBound + span.upperBound) / 2 }
        let c = min(max(current, lo), hi)
        return min(max(c + jitter, lo), hi)
    }

    /// 窓の位置監視の間隔（秒）。静止中は低頻度（5Hz）、窓が動いた直後は高頻度（30Hz）
    static let idlePollInterval: TimeInterval = 0.2
    static let activePollInterval: TimeInterval = 1.0 / 30
    static let activeHoldSeconds: TimeInterval = 1.0

    /// 窓が動いた直後（activeHoldSeconds 未満）は高頻度、それ以外は低頻度の監視間隔を返す
    static func pollInterval(now: TimeInterval, lastMove: TimeInterval) -> TimeInterval {
        (now >= lastMove && (now - lastMove) < activeHoldSeconds) ? activePollInterval : idlePollInterval
    }
}
// PURE-END

/// 画面に出ている窓 1 枚（Cocoa 座標）
struct PerchWindow {
    let id: CGWindowID
    let frame: CGRect
    var span: ClosedRange<CGFloat>?      // 上辺のうち手前の窓に隠れていない最長の区間
}

final class Perch {
    weak var app: App?
    init(app: App) { self.app = app }

    /// 跳んでいる／落ちている最中
    var inFlight: Bool { app?.isAnimating("flight") ?? false }
    var windowsProvider: (() -> [PerchWindow])?        // 確認用：窓の一覧の差し替え（既定は本物の窓）
    private(set) var perched = false
    private var winID: CGWindowID?
    private var lastFrame = CGRect.zero  // 乗っている窓の、前回の位置
    private var pollTimer: Timer?
    private var currentPollInterval: TimeInterval = 0
    private var lastMoveTime: TimeInterval = -Double.infinity
    private var fallingNow = false

    deinit { pollTimer?.invalidate() }

    var enabled: Bool {
        get { app?.defaults.object(forKey: "perch") as? Bool ?? false }
        set {
            app?.defaults.set(newValue, forKey: "perch")
            guard !newValue else { return }
            // 切ったら降りる（跳んでいる途中ならそこから落ちる。もう落ちている最中ならそのまま）
            if perched || (inFlight && !fallingNow) { fall() }
        }
    }

    // MARK: 窓の一覧

    /// 手前から順の窓。layer 0・自分以外・見える・十分な大きさだけ。span は手前の窓との重なりを見て決める
    func windows() -> [PerchWindow] {
        if let p = windowsProvider { return p() }          // 確認用：窓の一覧を差し替える（案 24 の確認。本物の窓に左右されない）
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]], let mainH = NSScreen.screens.first?.frame.height else { return [] }
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        var out: [PerchWindow] = []
        for d in list {
            guard (d[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let pid = (d[kCGWindowOwnerPID as String] as? NSNumber)?.intValue, pid != me,
                  ((d[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.1,
                  let num = (d[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: bd as CFDictionary),
                  cg.width >= 200, cg.height >= 120 else { continue }
            out.append(PerchWindow(id: num, frame: PerchGeo.cocoa(fromCG: cg, mainHeight: mainH), span: nil))
        }
        for i in out.indices {
            out[i].span = PerchGeo.visibleSpan(top: out[i].frame, front: out[..<i].map { $0.frame })
        }
        return out
    }

    /// 1 枚の窓の今の位置。画面に出ていなければ nil（消えた・最小化・別スペース）
    private func frame(of id: CGWindowID) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let d = list.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }),
              (d[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true,
              let bd = d[kCGWindowBounds as String] as? NSDictionary,
              let cg = CGRect(dictionaryRepresentation: bd as CFDictionary),
              let mainH = NSScreen.screens.first?.frame.height else { return nil }
        return PerchGeo.cocoa(fromCG: cg, mainHeight: mainH)
    }

    /// 窓の上辺に乗っても、頭が画面の上からはみ出さないか
    private func fits(top: CGFloat, screen: NSScreen) -> Bool {
        guard let app else { return false }
        return top + app.petSize.height <= screen.visibleFrame.maxY
    }

    // MARK: 落としたとき

    func afterDrop() {
        unperch()
        guard enabled, let app, let screen = app.petScreen else { return }
        let f = app.petFrame
        let ws = windows()
        let tops = ws.map { (y: $0.frame.maxY, span: $0.span) }
        guard let i = PerchGeo.snapIndex(feetY: f.minY, centerX: f.midX, tops: tops),
              fits(top: ws[i].frame.maxY, screen: screen) else { return }   // 乗れる窓が無ければその場に置くだけ
        app.movePet(to: CGPoint(x: f.minX, y: ws[i].frame.maxY))
        attach(to: ws[i])
        app.scene.squash(0.05)
    }

    /// 落とさずに乗るのをやめる（入力欄のそばへ行くとき。TypeFollow.swift）
    func detach() { if perched { unperch() } }

    /// 戻ったあと：足もとの窓に乗り直す。乗れなかった（窓が閉じた・動いた）うえ、地面より上なら落ちる
    func reattachOrFall() {
        afterDrop()
        guard !perched, let app, let s = app.petScreen else { return }
        if app.petOrigin.y > s.visibleFrame.minY + 1 { fall() }
    }

    func cancelFlight() {
        app?.cancelAnimation("flight")
        app?.scene.airHeight = 0
        fallingNow = false
        unperch()
    }

    // MARK: 乗っている間（専用タイマーでアダプティブに追従。静止中は低頻度にし、IdlePause を妨げない）

    private func attach(to w: PerchWindow) {
        perched = true
        winID = w.id
        lastFrame = w.frame
        lastMoveTime = -Double.infinity
        schedulePoll(interval: PerchGeo.idlePollInterval)
    }

    private func unperch() {
        perched = false; winID = nil
        pollTimer?.invalidate(); pollTimer = nil
        currentPollInterval = 0
    }

    private func schedulePoll(interval: TimeInterval) {
        guard perched else { return }
        if pollTimer != nil && abs(currentPollInterval - interval) < 1e-6 { return }
        pollTimer?.invalidate()
        currentPollInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval >= PerchGeo.idlePollInterval ? 0.05 : 0.005
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    private func tick() {
        guard perched, let id = winID, let app else { unperch(); return }
        // 非表示中・画面ロック・画面スリープ中は窓位置チェックをスキップ
        if app.mo.concealed || app.away.screenLockedOrOff || CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
            if currentPollInterval != PerchGeo.idlePollInterval { schedulePoll(interval: PerchGeo.idlePollInterval) }
            return
        }
        guard !app.view.dragging, !inFlight else { return }
        guard let now = frame(of: id) else { fall(); return }
        let t = CACurrentMediaTime()
        let dx = now.minX - lastFrame.minX, dy = now.maxY - lastFrame.maxY
        lastFrame = now
        if dx != 0 || dy != 0 {
            lastMoveTime = t
            if app.strolling { app.stopStroll() }
            let o = app.petOrigin
            app.movePet(to: CGPoint(x: o.x + dx, y: o.y + dy))
            app.idle.wake()
            if let s = app.petScreen, app.petFrame.maxY > s.visibleFrame.maxY + 0.5 { fall(); return }
        }
        schedulePoll(interval: PerchGeo.pollInterval(now: t, lastMove: lastMoveTime))
    }

    // MARK: 落ちる（重力っぽく加速）

    private func fall() {
        guard let app else { return }
        unperch()
        let start = app.petOrigin
        let ground = app.petScreen?.visibleFrame.minY ?? start.y
        let h = start.y - ground
        guard h > 1 else { app.cancelAnimation("flight"); land(); return }
        fallingNow = true
        app.scene.play(.jumping)
        let g = 2400.0, dur = (2 * Double(h) / g).squareRoot()
        app.animate("flight", duration: dur, step: { [weak self] k in
            guard let app = self?.app else { return }
            let t = k * dur
            let y = max(ground, start.y - CGFloat(0.5 * g * t * t))
            app.movePet(to: CGPoint(x: start.x, y: y))
            app.scene.airHeight = y - ground
        }, done: { [weak self] in self?.land() })
    }

    private func land() {
        fallingNow = false
        guard let app else { return }
        app.scene.airHeight = 0
        app.scene.play(.jumping, loops: 1)
        app.scene.squash(0.12)
        app.savePosition()
    }

    // MARK: 散歩の番

    /// 散歩の番が来たとき。窓の上り下りをしたら true（そのときは普通の散歩はしない）
    func strollTurn() -> Bool {
        guard enabled, !inFlight else { return false }
        if perched {
            if Double.random(in: 0..<1) < 0.08 { fall(); return true }
            return false
        }
        guard Double.random(in: 0..<1) < 0.15 else { return false }
        return tryJump()
    }

    func tryJump() -> Bool {
        guard let app, let screen = app.petScreen else { return false }
        let f = app.petFrame, w = f.width, feet = f.minY
        // 同じ画面で、見えている上辺がキャラ幅＋20 以上、いまの足より 40pt 以上高く、乗っても頭がはみ出さず、
        // 横 600pt 以内に着地できる窓のうち、いちばん手前のもの（遠い窓が手前にあっても、届く窓をあきらめない）
        let jitter = CGFloat.random(in: -60...60)
        var found: (PerchWindow, CGFloat)?
        for win in windows() {
            guard let s = win.span, s.upperBound - s.lowerBound >= w + 20,
                  win.frame.maxY >= feet + 40, fits(top: win.frame.maxY, screen: screen) else { continue }
            let probe = CGPoint(x: (s.lowerBound + s.upperBound) / 2, y: win.frame.maxY - 1)
            guard NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(probe) }) === screen else { continue }
            let cx = PerchGeo.landingCenter(current: f.midX, span: s, width: w, jitter: jitter)
            guard abs(cx - f.midX) <= 600 else { continue }
            found = (win, cx); break
        }
        guard let (t, cx) = found else { return false }
        jump(to: CGPoint(x: cx - w / 2, y: t.frame.maxY), window: t)
        return true
    }

    /// 放物線で 0.75 秒かけて跳ぶ（横は ease-in-out、縦は放物線）
    private func jump(to end: CGPoint, window: PerchWindow) {
        guard let app else { return }
        fallingNow = false
        app.scene.play(.jumping)
        let start = app.petOrigin, dur = 0.75
        app.animate("flight", duration: dur, step: { k in
            let e = CGFloat(k * k * (3 - 2 * k))              // 横の進み（ゆっくり出てゆっくり着く）
            let kk = CGFloat(k)
            let arc = 90 * 4 * kk * (1 - kk)                  // 頂点で 90pt 持ち上げる
            app.movePet(to: CGPoint(x: start.x + (end.x - start.x) * e, y: start.y + (end.y - start.y) * kk + arc))
            app.scene.airHeight = arc
        }, done: { [weak self] in
            guard let self, let app = self.app else { return }
            app.scene.airHeight = 0
            app.scene.play(.jumping, loops: 1)
            app.scene.squash(0.12)
            self.attach(to: window)
            app.savePosition()
        })
    }

    /// 乗っている間は、キャラが窓の上からはみ出しすぎない範囲だけ歩く
    func strollRange(default r: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        guard perched, let w = app?.petSize.width else { return r }
        return PerchGeo.strollRange(default: r, winMinX: lastFrame.minX, winMaxX: lastFrame.maxX, width: w)
    }
}
