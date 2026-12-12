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

    private(set) var inFlight = false    // 跳んでいる／落ちている最中
    private(set) var perched = false
    private var winID: CGWindowID?
    private var lastFrame = CGRect.zero  // 乗っている窓の、前回の位置
    private var watch: Timer?            // 乗っている間だけ動かす
    private var flight: Timer?
    private var fallingNow = false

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

    /// キャラがいま居る画面
    private func currentScreen() -> NSScreen? {
        guard let p = app?.panel else { return nil }
        let c = CGPoint(x: p.frame.midX, y: p.frame.midY)
        return NSScreen.screens.first { $0.frame.contains(c) } ?? p.screen ?? NSScreen.screens.first
    }

    /// 窓の上辺に乗っても、頭が画面の上からはみ出さないか
    private func fits(top: CGFloat, screen: NSScreen) -> Bool {
        guard let p = app?.panel else { return false }
        return top + p.frame.height <= screen.visibleFrame.maxY
    }

    // MARK: 落としたとき

    func afterDrop() {
        unperch()
        guard enabled, let app, let p = app.panel, let screen = currentScreen() else { return }
        let ws = windows()
        let tops = ws.map { (y: $0.frame.maxY, span: $0.span) }
        guard let i = PerchGeo.snapIndex(feetY: p.frame.minY, centerX: p.frame.midX, tops: tops),
              fits(top: ws[i].frame.maxY, screen: screen) else { return }   // 乗れる窓が無ければその場に置くだけ
        p.setFrameOrigin(CGPoint(x: p.frame.minX, y: ws[i].frame.maxY))
        attach(to: ws[i])
        app.scene.squash(0.05)
    }

    func cancelFlight() {
        flight?.invalidate(); flight = nil
        inFlight = false; fallingNow = false
        unperch()
    }

    // MARK: 乗っている間

    private func attach(to w: PerchWindow) {
        perched = true
        winID = w.id
        lastFrame = w.frame
        watch?.invalidate()
        watch = app?.every(1.0 / 15) { [weak self] in self?.tick() }
    }

    private func unperch() {
        perched = false; winID = nil
        watch?.invalidate(); watch = nil
    }

    private func tick() {
        guard perched, let id = winID, let app, let p = app.panel, !app.view.dragging, !inFlight else { return }
        guard let now = frame(of: id) else { fall(); return }
        let dx = now.minX - lastFrame.minX, dy = now.maxY - lastFrame.maxY
        lastFrame = now
        if dx != 0 || dy != 0 {
            if app.strollTimer != nil { app.stopStroll() }
            p.setFrameOrigin(CGPoint(x: p.frame.minX + dx, y: p.frame.minY + dy))
            if let s = currentScreen(), p.frame.maxY > s.visibleFrame.maxY + 0.5 { fall() }
        }
    }

    // MARK: 落ちる

    private func fall() {
        guard let app, let p = app.panel else { return }
        unperch()
        flight?.invalidate()
        inFlight = true; fallingNow = true
        let ground = currentScreen()?.visibleFrame.minY ?? p.frame.minY
        app.scene.play(.jumping)
        var v: CGFloat = 0
        var last = Date()
        flight = app.every(1.0 / 60) { [weak self] in
            guard let self, let p = self.app?.panel else { return }
            let now = Date()
            let dt = CGFloat(min(0.05, now.timeIntervalSince(last))); last = now
            v += 2400 * dt                                   // 重力っぽい加速（pt/s²）
            let y = p.frame.minY - v * dt
            if y > ground { p.setFrameOrigin(CGPoint(x: p.frame.minX, y: y)); return }
            p.setFrameOrigin(CGPoint(x: p.frame.minX, y: ground))
            self.land()
        }
    }

    private func land() {
        flight?.invalidate(); flight = nil
        inFlight = false; fallingNow = false
        guard let app else { return }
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
        guard let app, let p = app.panel, let screen = currentScreen() else { return false }
        let w = p.frame.width
        let feet = p.frame.minY
        // 同じ画面で、見えている上辺がキャラ幅＋20 以上、いまの足より 40pt 以上高く、乗っても頭がはみ出さず、
        // 横 600pt 以内に着地できる窓のうち、いちばん手前のもの（遠い窓が手前にあっても、届く窓をあきらめない）
        let jitter = CGFloat.random(in: -60...60)
        var found: (PerchWindow, CGFloat)?
        for win in windows() {
            guard let s = win.span, s.upperBound - s.lowerBound >= w + 20,
                  win.frame.maxY >= feet + 40, fits(top: win.frame.maxY, screen: screen) else { continue }
            let probe = CGPoint(x: (s.lowerBound + s.upperBound) / 2, y: win.frame.maxY - 1)
            guard NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(probe) }) === screen else { continue }
            let cx = PerchGeo.landingCenter(current: p.frame.midX, span: s, width: w, jitter: jitter)
            guard abs(cx - p.frame.midX) <= 600 else { continue }
            found = (win, cx); break
        }
        guard let (t, cx) = found else { return false }
        jump(to: CGPoint(x: cx - w / 2, y: t.frame.maxY), window: t)
        return true
    }

    /// 放物線で 0.75 秒かけて跳ぶ
    private func jump(to end: CGPoint, window: PerchWindow) {
        guard let app, let p = app.panel else { return }
        flight?.invalidate()
        inFlight = true; fallingNow = false
        app.scene.play(.jumping)
        let start = p.frame.origin, dur = 0.75, t0 = Date()
        flight = app.every(1.0 / 60) { [weak self] in
            guard let self, let p = self.app?.panel else { return }
            let k = CGFloat(min(1, Date().timeIntervalSince(t0) / dur))
            let arc = 90 * 4 * k * (1 - k)                   // 頂点で 90pt 持ち上げる
            p.setFrameOrigin(CGPoint(x: start.x + (end.x - start.x) * k,
                                     y: start.y + (end.y - start.y) * k + arc))
            guard k >= 1 else { return }
            self.flight?.invalidate(); self.flight = nil
            self.inFlight = false
            self.app?.scene.play(.jumping, loops: 1)
            self.app?.scene.squash(0.12)
            self.attach(to: window)
            self.app?.savePosition()
        }
    }

    /// 乗っている間は、キャラが窓の上からはみ出しすぎない範囲だけ歩く
    func strollRange(default r: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        guard perched, let w = app?.panel?.frame.width else { return r }
        return PerchGeo.strollRange(default: r, winMinX: lastFrame.minX, winMaxX: lastFrame.maxX, width: w)
    }
}
