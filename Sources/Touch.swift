// touch レーン（案 16・19・24・23）の配線。マウス・ドラッグにかかわる動きを App につなぐ（中身は TextDrop / Hover / Toss / Peek）
// ・マウスの入口は IdleGovernor の pointerEvent / pointerStep 1 つ（描いていない間も届く。体の上は PetView の tracking area から）。
//   ホバー（案 19）とひょっこり（案 23）は、描くたび（frame）とそこから呼ぶ touchTick で見る（入口を 2 つ作らない）
import AppKit

extension App {
    /// 起動時の配線（確認用アプリでも startDesktop から呼ばれる）。main.swift が決めた動きに、足すだけにする
    func touchStart() {
        view.onDropText = { [weak self] t in self?.away.touched(); self?.textDrop.handle(t) }     // 案 16
        view.onDropTextTooLarge = { [weak self] in self?.away.touched(); self?.textDrop.rejectTooLarge() }
        view.onPointer = { [weak self] in self?.idle.pointerEvent() }                             // 体の上のマウスの動き（perf-1）
        view.updateTrackingAreas()                                                                // 窓に入る前でも、ここで入れておく（何度呼んでも 1 つ）
        let move = view.onMove
        view.onMove = { [weak self] o in move?(o); self?.toss.track(o) }                          // 案 24：位置をためて速さを出す
        let click = view.onClick
        view.onClick = { [weak self] in self?.peek.restore(); click?() }                          // 案 23：クリックで画面の中へ戻る
        let stroke = onStroke
        onStroke = { [weak self] in stroke?(); self?.hover.noteStroke() }                         // 案 19：頭なでのあいだは出さない
    }

    /// つかんだとき：ひょっこりの待ちをやめる・ホバーを消す・傾きを始める
    func touchDragStart() {
        peek.leave(); hover.cancel(); toss.begin()
    }

    /// 放したとき：勢いがあれば投げる（案 24）／外側のはしまで運んでいたら待ちに入る（案 23）。true なら通常の放し方（画面の中へ収める）はしない
    func touchDragEnd() -> Bool {
        let thrown = toss.release()
        toss.settleTilt()
        if thrown { return true }
        if peek.drop() { scene.play(.jumping, loops: 1); return true }
        return false
    }

    /// 描くたび（frame）と、描かないで待っている間のマウスの動き（pointerTick）から呼ぶ。mouse は確認用（マウス位置を与えて試す）
    func touchTick(_ dt: TimeInterval, mouse: CGPoint? = nil) {
        guard hover.autoTick else { return }                       // 確認用：時刻とマウスを与えて 1 回ずつ試すあいだは止める
        let m = mouse ?? hover.mouseOverride ?? NSEvent.mouseLocation
        hover.tick(mouse: m)
        peek.tick(mouse: m)
    }
}
