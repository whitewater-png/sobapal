// 案 18 呼ぶと来る：⌃⌥⌘K（または「ここへおいで」）で、マウスのある画面へ移り、マウスの真下あたりまで歩いてくる
import AppKit

// PURE-BEGIN 純粋な部分（行き先の x の計算・端の扱い）
enum SummonLogic {
    /// これ以下の距離なら歩かない（App.walkTo と同じ 30pt）
    static let minWalk: CGFloat = 30
    /// ショートカットは P・M・J の 3 つが必須、K（呼ぶ）は足りなくても全体を止めない
    static let requiredChords = 3, totalChords = 4
    /// 登録できた数 → ショートカット全体が有効か（P・M・J の 3 つ以上）／K（呼ぶ）も使えるか（4 つそろった）
    static func keysActive(registered n: Int) -> Bool { n >= requiredChords }
    static func summonReady(registered n: Int) -> Bool { n >= totalChords }
    /// 登録に失敗したとき全部やめるか：P・M・J（番号 0〜2）は必須、K（3）だけなら続ける
    static func mustRegister(index i: Int) -> Bool { i < requiredChords }

    /// キャラの左端の x：中心がマウスの真下に来る。歩ける範囲（minX…maxX）は越えない。範囲が狭すぎるときは minX
    static func targetX(mouseX: CGFloat, petWidth: CGFloat, minX: CGFloat, maxX: CGFloat) -> CGFloat {
        guard maxX >= minX else { return minX }
        return min(max(mouseX - petWidth / 2, minX), maxX)
    }

    enum Plan: Equatable { case walk(to: CGFloat), arrived }
    static func plan(petX: CGFloat, mouseX: CGFloat, petWidth: CGFloat, minX: CGFloat, maxX: CGFloat) -> Plan {
        let x = targetX(mouseX: mouseX, petWidth: petWidth, minX: minX, maxX: maxX)
        return abs(x - petX) <= minWalk ? .arrived : .walk(to: x)
    }
}
// PURE-END

extension App {
    /// 呼ぶ。隠れている・つかまれている・飛んでいるときは何もしない。戻り値は確認用（動かした・手を振った）
    @discardableResult
    func summonPet(mouse: CGPoint? = nil) -> Bool {
        guard panel != nil, !petHidden, !mo.concealed, !view.dragging, !perch.inFlight else { return false }
        let m = mouse ?? NSEvent.mouseLocation
        away.touched()                                   // 眠っていたら起こす
        peek.leave()                                     // 画面のはしでひょっこり待っていたら、やめて歩いてくる（案 23）
        stopStroll()
        typeFollow.cancelFlight()                        // 入力欄のそばへ跳んでいる途中・読みかけなら止める（呼んだのに入力欄へ戻されない）
        cursorFollow.cancel(resetAnchor: false)
        cursorFollow.setAnchor(m)
        // マウスが別の画面にあるときは、その画面へ移ってから歩く
        if let s = NSScreen.screens.first(where: { $0.frame.contains(m) }), s != petScreen { movePet(to: s) }
        guard let vis = petScreen?.visibleFrame, vis.maxX - petSize.width >= vis.minX else { return false }
        let range = perch.strollRange(default: vis.minX...(vis.maxX - petSize.width))   // 窓の上にいるときは窓のふちまで
        let reply = line("summon_reply", "はーい、いま行きます。")
        if !quiet.holding { bubble.say(reply, near: petFrame, hold: 3) }               // 邪魔しないモード中は文を出さない（動きだけ）
        switch SummonLogic.plan(petX: petOrigin.x, mouseX: m.x, petWidth: petSize.width, minX: range.lowerBound, maxX: range.upperBound) {
        case .arrived:
            if !mo.reduced { scene.play(.waving, loops: 1) }
            return true
        case .walk(let x):
            if mo.reduced { typeFollow.cancelFlight(); movePet(to: CGPoint(x: x, y: petOrigin.y)); savePosition() }   // 「じっとしている」ときは歩かず、その場で寄る
            else { walkTo(x: x, fast: true) }
            return true
        }
    }

    @objc func summonFromMenu() { summonPet() }
}
