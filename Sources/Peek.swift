// 案 23 画面のはしでひょっこり：キャラを画面の外側のはし（その向きに隣の画面がない左右のはし）まで運んで放すと、
// 体の半分ほど（45%）が画面の外に出た位置で待つ。マウスが 150pt 以内に近づくと顔を出す位置（15% だけ外）まで出てきて、190pt より離れると戻る。
// ・隣に画面がある側・Dock などで画面のはしが欠けている側では使わない。待っているあいだは散歩・回避をしない
// ・クリックで画面の中へ戻る。ドラッグで元に戻せる（つかむと待ちをやめる）
// ・clampToScreen は今まで必ず画面の中へ戻していたが、待っているあいだだけ、その側へのはみ出しを許す（PeekPure.clampX）
// ・「なめらか表示（実験）」でも同じ位置になる（窓は画面全体のまま、体の位置だけが外へ出る）
import AppKit

// PURE-BEGIN 純粋な部分（外側のはしの判定・はみ出す量・近づいたら出る・clamp の許容）
enum PeekPure {
    enum Edge: String { case left, right }
    static let hideRate = 0.45                       // 待っているとき、体の幅のうち画面の外に出す割合
    static let outRate = 0.15                        // 顔を出しているとき
    static let comeDist = 150.0, leaveDist = 190.0   // マウスがこの距離以内で出る・これより離れたら戻る（出入りでばたつかない）
    static let edgeReach = 24.0                      // 放したとき、体のはしが画面のはしからこの距離以内なら「はしまで運んだ」
    static let slop = 1.5

    /// その側が外側のはしか：Dock などで欠けておらず、体がはみ出す幅（体の幅ぶん）に、体の高さで隣の画面が入らない
    static func isOuter(_ e: Edge, screen: CGRect, visible: CGRect, others: [CGRect], pet: CGRect) -> Bool {
        let strip: CGRect
        switch e {
        case .left:
            guard abs(visible.minX - screen.minX) <= 1 else { return false }
            strip = CGRect(x: screen.minX - pet.width, y: pet.minY, width: pet.width, height: pet.height)
        case .right:
            guard abs(visible.maxX - screen.maxX) <= 1 else { return false }
            strip = CGRect(x: screen.maxX, y: pet.minY, width: pet.width, height: pet.height)
        }
        return !others.contains { $0.intersects(strip) }
    }

    /// 放した体の位置が、外側のはしまで運んだものか。どちらのはしか（遠いほうは見ない）
    static func dropEdge(frame: CGRect, screen: CGRect, visible: CGRect, others: [CGRect]) -> Edge? {
        let l = frame.minX <= screen.minX + edgeReach && isOuter(.left, screen: screen, visible: visible, others: others, pet: frame)
        let r = frame.maxX >= screen.maxX - edgeReach && isOuter(.right, screen: screen, visible: visible, others: others, pet: frame)
        if l && r { return frame.minX - screen.minX <= screen.maxX - frame.maxX ? .left : .right }
        return l ? .left : r ? .right : nil
    }

    /// 待つ位置（out なら顔を出す位置）の、キャラの左端 x
    static func originX(_ e: Edge, width: Double, screen: CGRect, out: Bool) -> Double {
        let r = out ? outRate : hideRate
        return e == .left ? screen.minX - width * r : screen.maxX - width * (1 - r)
    }
    /// 全部が画面の中に収まる位置（クリックで戻るとき）
    static func visibleX(_ e: Edge, width: Double, screen: CGRect) -> Double { e == .left ? screen.minX : screen.maxX - width }

    /// マウスから矩形までの距離（中なら 0）
    static func distance(from m: CGPoint, to r: CGRect) -> Double {
        hypot(max(r.minX - m.x, 0, m.x - r.maxX), max(r.minY - m.y, 0, m.y - r.maxY))
    }
    /// 顔を出すか。出ているときは離れる距離を長くして、境目で出入りを繰り返さない
    static func shouldBeOut(distance: Double, currentlyOut: Bool) -> Bool { distance <= (currentlyOut ? leaveDist : comeDist) }

    /// clampToScreen の x。待っているあいだは、その側へだけはみ出しを許す。ほかは今まで通り可視範囲の中
    static func clampX(_ x: Double, minX: Double, maxX: Double, width: Double, edge: Edge?) -> Double {
        let lo = minX - (edge == .left ? width * hideRate : 0)
        let hi = maxX - width + (edge == .right ? width * hideRate : 0)
        return min(max(x, lo), max(lo, hi))
    }

    /// いまの位置が、待ち位置〜顔を出す位置のあいだか（歩く・呼ばれる・別の画面へ移すなどで外れたら、待ちではない）
    static func isPeekX(_ x: Double, edge: Edge, width: Double, screen: CGRect) -> Bool {
        let a = originX(edge, width: width, screen: screen, out: false), b = originX(edge, width: width, screen: screen, out: true)
        return x >= min(a, b) - slop && x <= max(a, b) + slop
    }
}
// PURE-END

final class PeekBox {
    weak var app: App?
    private var edge: PeekPure.Edge?
    private(set) var out = false                          // 顔を出しているか
    private(set) var outCount = 0                         // 確認用：顔を出した回数
    init(app: App) { self.app = app }

    var enabled: Bool { app?.defaults.object(forKey: "petPeek") as? Bool ?? false }      // 既定オフ（StudioPrefs.specs と同じ）

    /// 待っている側（外れていたら待ちをやめて nil）。clampToScreen・散歩の判断はこれを通す
    func validEdge() -> PeekPure.Edge? {
        guard let e = edge else { return nil }
        guard let app, enabled, let s = app.petScreen else { edge = nil; out = false; app?.clampToScreen(); return nil }
        let others = NSScreen.screens.filter { $0 != s }.map { $0.frame }
        // 待ち位置へ動いている最中（はしから 24pt 以内の画面の中で放したときは、動き始めの位置が範囲の外）は、位置では外さない
        if PeekPure.isPeekX(Double(app.petFrame.minX), edge: e, width: Double(app.petSize.width), screen: s.frame) || app.isAnimating("peek"),
           PeekPure.isOuter(e, screen: s.frame, visible: s.visibleFrame, others: others, pet: app.petFrame) { return e }
        edge = nil; out = false
        app.clampToScreen()          // 待ちが外れた（Dock を動かした・設定を切った・隣の画面ができた）ら、半分外のまま残さず画面の中へ戻す（edge は先に nil なので再入しても 1 回）
        return nil
    }
    var waiting: Bool { validEdge() != nil }

    /// 待ちをやめる（つかまれた・投げた・呼ばれた）。動いている最中の出入りも止める
    func leave() {
        guard edge != nil else { return }
        edge = nil; out = false
        app?.cancelAnimation("peek")
    }

    // MARK: 放したとき
    /// 外側のはしまで運んでいたら、待ち位置へ入って true（通常の「画面の中へ収める」はしない）。そうでなければ false
    func drop() -> Bool {
        leave()
        guard let app, enabled, let s = app.petScreen else { return false }
        let others = NSScreen.screens.filter { $0 != s }.map { $0.frame }
        guard let e = PeekPure.dropEdge(frame: app.petFrame, screen: s.frame, visible: s.visibleFrame, others: others) else { return false }
        edge = e; out = false
        let f = app.petFrame, vis = s.visibleFrame
        let y = min(max(f.minY, vis.minY), vis.maxY - f.height)
        move(to: CGPoint(x: CGFloat(PeekPure.originX(e, width: Double(f.width), screen: s.frame, out: false)), y: y), duration: 0.2) { [weak app] in
            app?.savePosition()
        }
        return true
    }

    // MARK: 待っているあいだ（マウスの位置を見る。touchTick から）
    func tick(mouse m: CGPoint) {
        guard let app, !app.view.dragging, !app.view.pressed, !app.mo.concealed, !app.away.asleep,
              let e = validEdge(), let s = app.petScreen else { return }
        let w = app.petSize.width
        let hiddenX = CGFloat(PeekPure.originX(e, width: Double(w), screen: s.frame, out: false))      // 距離は待ち位置の枠で測る（出入りで変わらない）
        let rect = CGRect(x: hiddenX, y: app.petOrigin.y, width: w, height: app.petSize.height)
        let want = PeekPure.shouldBeOut(distance: PeekPure.distance(from: m, to: rect), currentlyOut: out)
        guard want != out else { return }
        out = want
        if want { outCount += 1 }
        move(to: CGPoint(x: CGFloat(PeekPure.originX(e, width: Double(w), screen: s.frame, out: want)), y: app.petOrigin.y), duration: 0.22)
    }

    /// クリックされたら、画面の中へ戻る
    func restore() {
        guard let app, let e = validEdge(), let s = app.petScreen else { return }
        edge = nil; out = false
        move(to: CGPoint(x: CGFloat(PeekPure.visibleX(e, width: Double(app.petSize.width), screen: s.frame)), y: app.petOrigin.y), duration: 0.25) { [weak app] in
            app?.clampToScreen(); app?.savePosition()
        }
    }

    /// 動かす。「じっとしている」・視差効果を減らすときは動かさず、その位置へ移す
    private func move(to target: CGPoint, duration: Double, then: (() -> Void)? = nil) {
        guard let app else { return }
        let start = app.petOrigin
        if app.mo.reduced || abs(start.x - target.x) < 0.5 {
            app.cancelAnimation("peek"); app.movePet(to: target); then?(); return
        }
        app.animate("peek", duration: duration, step: { [weak app] k in
            let e = CGFloat(k * k * (3 - 2 * k))
            app?.movePet(to: CGPoint(x: start.x + (target.x - start.x) * e, y: start.y + (target.y - start.y) * e))
        }, done: { then?() })
    }
}
