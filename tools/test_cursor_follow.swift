import Foundation
import CoreGraphics
// カーソルについていく（CursorFollowLogic）の純粋部分の試験。tools/test_cursor_follow.sh から
var total = 0, failed = 0
func check(_ c: Bool, _ m: String, line: Int = #line) { total += 1; if !c { failed += 1; print("FAIL(\(line)): \(m)") } }
typealias L = CursorFollowLogic
let pet = CGSize(width: 120, height: 130)
let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)

// ---- 4象限の配置（右下 → 左下 → 右上 → 左上） ----
let mid = CGPoint(x: 600, y: 500)
let br = L.target(mouse: mid, size: pet, visible: screen)
check(br == CGPoint(x: 600 + L.gapX, y: 500 - L.gapY - 130), "中央ではカーソルの右下（右＋34・下 24）")
if let br { check(!CGRect(origin: br, size: pet).contains(mid), "停止位置はカーソル先端と重ならない") }

// 右端（右下に入らない → 左下）
let nearRight = CGPoint(x: 1380, y: 500)
let bl = L.target(mouse: nearRight, size: pet, visible: screen)
check(bl == CGPoint(x: 1380 - L.gapX - 120, y: 500 - L.gapY - 130), "右端では左下へ自動回避")

// 下端（右下・左下に入らない → 右上）
let nearBottom = CGPoint(x: 600, y: 80)
let tr = L.target(mouse: nearBottom, size: pet, visible: screen)
check(tr == CGPoint(x: 600 + L.gapX, y: 80 + L.gapY), "下端では右上へ自動回避")

// 右下隅（右下・左下・右上に入らない → 左上）
let bottomRight = CGPoint(x: 1380, y: 80)
let tl = L.target(mouse: bottomRight, size: pet, visible: screen)
check(tl == CGPoint(x: 1380 - L.gapX - 120, y: 80 + L.gapY), "右下隅では左上へ自動回避")

// 狭い画面（どの象限にも完全には入らないが画面内に収めつつカーソルから離れる側を選ぶ）
let tiny = CGRect(x: 0, y: 0, width: 260, height: 220)
if let p = L.target(mouse: CGPoint(x: 60, y: 120), size: pet, visible: tiny) {
    let r = CGRect(origin: p, size: pet)
    check(tiny.contains(r), "狭い画面でも画面内に収まる")
    check(!r.contains(CGPoint(x: 60, y: 120)), "狭い画面でもカーソルに重ならない側を選ぶ")
} else {
    check(false, "狭い画面でも nil にならない")
}

// マルチディスプレイ（x が負の左画面）
let leftScreen = CGRect(x: -1920, y: 0, width: 1920, height: 1050)
check(L.target(mouse: CGPoint(x: -1000, y: 600), size: pet, visible: leftScreen) == CGPoint(x: -1000 + L.gapX, y: 600 - L.gapY - 130), "左ディスプレイ（x が負）でも右下")

// 不正入力
check(L.target(mouse: CGPoint(x: CGFloat.nan, y: 100), size: pet, visible: screen) == nil, "NaN 座標は nil")
check(L.target(mouse: mid, size: .zero, visible: screen) == nil, "サイズ 0 は nil")

// ---- 追従開始判定（デッドゾーン & キャラの上では逃げない） ----
let petFrame = CGRect(origin: CGPoint(x: 600 + L.gapX, y: 500 - L.gapY - 130), size: pet)
check(!L.shouldStart(anchor: mid, mouse: CGPoint(x: 640, y: 510), petFrame: petFrame), "90pt 以内の小さな動きでは動き出さない")
check(!L.shouldStart(anchor: mid, mouse: CGPoint(x: petFrame.midX, y: petFrame.midY), petFrame: petFrame), "キャラの体の上に乗っているときは逃げない（クリック・ドラッグできる）")
check(L.shouldStart(anchor: mid, mouse: CGPoint(x: 750, y: 560), petFrame: petFrame), "90pt より大きく動いてキャラの外なら追従を始める")

// ---- 遅延時間（小さく動いたときは標準、大きく動いたときは短め） ----
check(L.delay(anchor: mid, mouse: CGPoint(x: 710, y: 500)) == L.followDelay, "110pt 移動は標準の待ち時間")
check(L.delay(anchor: mid, mouse: CGPoint(x: 900, y: 500)) == L.quickDelay, "300pt 移動は短い待ち時間")

// ---- 滑らかな移動ステップ ----
var cur = CGPoint(x: 100, y: 100)
let dst = CGPoint(x: 500, y: 300)
var steps = 0, arrived = false, prevDist = hypot(dst.x - cur.x, dst.y - cur.y)
while steps < 200 {
    let r = L.step(current: cur, target: dst, dt: 1.0 / 60.0, speedScale: 1.0)
    cur = r.next; steps += 1
    let d = hypot(dst.x - cur.x, dst.y - cur.y)
    check(d <= prevDist + 0.001, "毎ステップ目標に近づく")
    prevDist = d
    if r.arrived { arrived = true; break }
}
check(arrived && cur == dst && steps > 10 && steps < 120, "滑らかに 0.2〜2 秒以内で到着する（steps=\(steps)）")

// 5 段階の速度倍率で速度が単調に増えること
let sSlow = L.step(current: CGPoint(x: 0, y: 0), target: CGPoint(x: 400, y: 0), dt: 1.0 / 60.0, speedScale: 0.5).speed
let sMid = L.step(current: CGPoint(x: 0, y: 0), target: CGPoint(x: 400, y: 0), dt: 1.0 / 60.0, speedScale: 1.0).speed
let sFast = L.step(current: CGPoint(x: 0, y: 0), target: CGPoint(x: 400, y: 0), dt: 1.0 / 60.0, speedScale: 2.0).speed
check(sSlow < sMid && sMid < sFast && sFast > sSlow * 3.0, "速度設定（0.5→1.0→2.0）で明確に速さが変わる（\(Int(sSlow)) / \(Int(sMid)) / \(Int(sFast))）")

// 向き判定（チャタリング防止）
check(L.facing(dx: 20) == 1 && L.facing(dx: -20) == -1 && L.facing(dx: 5) == 0 && L.facing(dx: -5) == 0, "左右反転は 12pt 以上の差のときだけ")

print(failed == 0 ? "OK test_cursor_follow \(total) 件" : "NG test_cursor_follow \(failed)/\(total) 件失敗")
exit(failed == 0 ? 0 : 1)
