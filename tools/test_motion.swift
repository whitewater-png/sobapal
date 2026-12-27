// Motion.swift の PURE 部分のテスト（tools/test_motion.sh から実行）
import Foundation

var failed = 0
func check(_ c: Bool, _ m: String, line: Int = #line) { if !c { failed += 1; print("FAIL(\(line)): \(m)") } }
func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

// 範囲・不正値
check(MotionPure.clamp(5, MotionPure.scaleRange, def: 1) == 1.8, "scale 上限")
check(MotionPure.clamp(0.1, MotionPure.scaleRange, def: 1) == 0.5, "scale 下限")
check(MotionPure.clamp(.nan, MotionPure.opacityRange, def: 1) == 1, "nan は既定値")
check(MotionPure.clamp(0.3, MotionPure.opacityRange, def: 1) == 0.3, "範囲内そのまま")

// 性格
check(MotionPure.mood(0).walk == 1 && MotionPure.mood(0).chat == 1 && MotionPure.mood(0).speed == 1, "いつも通り")
check(MotionPure.mood(99).walk == 1, "範囲外の性格は いつも通り")
check(MotionPure.mood(2).walk > 1 && MotionPure.mood(1).walk < 1, "元気は多く、おっとりは少なく")
check(MotionPure.mood(5).chat < 0.5, "無口")
check(near(MotionPure.strollChance(rate: 1, mood: 0, tick: 12), 1), "12秒で 1")
check(MotionPure.strollChance(rate: 0, mood: 2, tick: 4) == 0, "頻度 0 は歩かない")
check(MotionPure.strollChance(rate: 2, mood: 2, tick: 12) == 1, "上限 1")
check(near(MotionPure.chatGap(base: 600, rate: 2, mood: 0), 300), "話す頻度 2 倍なら間隔半分")
check(MotionPure.chatGap(base: 600, rate: 1, mood: 5) > 1000, "無口は間隔が長い")
check(near(MotionPure.walkSpeed(base: 90, setting: 2, mood: 0), 180), "速度")
check(MotionPure.walkSpeed(base: 90, setting: 100, mood: 2) <= 90 * 2 * 1.25 + 1e-9, "速度は範囲内に丸める")

// 省電力・動きを減らす
check(MotionPure.ecoActive(setting: true, lowPower: true, thermalHigh: false), "低電力で省電力")
check(!MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false), "通常は省電力にしない")
check(MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: true), "発熱で省電力")
check(!MotionPure.ecoActive(setting: false, lowPower: true, thermalHigh: true), "オフなら常に通常")
check(MotionPure.fps(active: true, eco: false) == 60 && MotionPure.fps(active: false, eco: false) == 20, "通常 fps")
check(MotionPure.fps(active: true, eco: true) == 30 && MotionPure.fps(active: false, eco: true) == 15, "省電力 fps")
check(MotionPure.reduced(still: true, system: false) && MotionPure.reduced(still: false, system: true) && !MotionPure.reduced(still: false, system: false), "動きを減らす")

// 回避と端避難
check(MotionPure.dodgeTarget(petMinX: 500, width: 100, mouseX: 560, minX: 0, maxX: 1000, dist: 160) == 340, "マウスが右寄りなら左へ")
check(MotionPure.dodgeTarget(petMinX: 500, width: 100, mouseX: 520, minX: 0, maxX: 1000, dist: 160) == 660, "マウスが左寄りなら右へ")
check(MotionPure.dodgeTarget(petMinX: 20, width: 100, mouseX: 100, minX: 0, maxX: 1000, dist: 160) == 180, "左端で逃げ場がなければ反対へ")
check(MotionPure.dodgeTarget(petMinX: 900, width: 100, mouseX: 900, minX: 0, maxX: 1000, dist: 160) == 740, "右端は左へ")
let tiny = MotionPure.dodgeTarget(petMinX: 0, width: 100, mouseX: 50, minX: 0, maxX: 100, dist: 160)
check(tiny >= 0 && tiny <= 0, "狭い画面は範囲に収める")

// 透明度・重なりフェード・表示
check(near(MotionPure.fadeTarget(opacity: 0.8, fade: false, over: true), 0.8), "フェード無効")
check(near(MotionPure.fadeTarget(opacity: 0.8, fade: true, over: false), 0.8), "重なっていない")
check(MotionPure.fadeTarget(opacity: 0.8, fade: true, over: true) < 0.3, "重なったら薄く")
check(MotionPure.fadeTarget(opacity: 0.25, fade: true, over: true) >= 0.08, "薄くしすぎない")
check(MotionPure.visible(hidden: false, shareHide: false, sharing: true), "共有中でも設定なしなら表示")
check(!MotionPure.visible(hidden: false, shareHide: true, sharing: true), "共有中は隠す")
check(MotionPure.visible(hidden: false, shareHide: true, sharing: false), "共有が終われば戻る")
check(!MotionPure.visible(hidden: true, shareHide: false, sharing: false), "一時隠し中")
let now = Date(timeIntervalSince1970: 1000)
check(MotionPure.hideUntil(minutes: 0, now: now) == nil, "0 分は無期限")
check(MotionPure.hideUntil(minutes: 10, now: now) == Date(timeIntervalSince1970: 1600), "10 分後")
check(MotionPure.hideUntil(minutes: -5, now: now) == nil, "負は無期限")
check(MotionPure.homeOrigin(visible: CGRect(x: 100, y: 50, width: 1000, height: 700), size: CGSize(width: 140, height: 150)) == CGPoint(x: 100 + 1000 - 140 - 40, y: 50), "画面の右下")

// 頭なで：頭の上で左右に 3 回折り返したら成立。1 回の通過・頭の外・クールダウン
var s = MotionPure.StrokeDetector()
var fired = 0, t = 0.0
for i in 0..<30 {                       // 左右に往復（1 コマ 12pt、10 コマごと折り返し）
    let x = Double(i / 10 % 2 == 0 ? i % 10 : 10 - i % 10) * 12
    if s.feed(x: x, inHead: true, t: t) { fired += 1 }
    t += 0.05
}
check(fired == 1, "往復で 1 回だけ成立 \(fired)")
var s2 = MotionPure.StrokeDetector(); fired = 0; t = 0
for i in 0..<10 { if s2.feed(x: Double(i) * 12, inHead: true, t: t) { fired += 1 }; t += 0.05 }
check(fired == 0, "一方向の通過は撫でではない")
var s3 = MotionPure.StrokeDetector(); fired = 0; t = 0
for i in 0..<30 {
    let x = Double(i / 10 % 2 == 0 ? i % 10 : 10 - i % 10) * 12
    if s3.feed(x: x, inHead: false, t: t) { fired += 1 }
    t += 0.05
}
check(fired == 0, "頭の外では成立しない")
var s4 = MotionPure.StrokeDetector(); fired = 0; t = 0
for i in 0..<30 {                       // ゆっくり（折り返しの間隔が長すぎる）
    let x = Double(i / 10 % 2 == 0 ? i % 10 : 10 - i % 10) * 12
    if s4.feed(x: x, inHead: true, t: t) { fired += 1 }
    t += 1.0
}
check(fired == 0, "遅すぎる動きは撫でではない")
var s5 = MotionPure.StrokeDetector(); fired = 0; t = 0
for i in 0..<200 {                      // 10 秒続けてもクールダウンで間引かれる
    let x = Double(i / 10 % 2 == 0 ? i % 10 : 10 - i % 10) * 12
    if s5.feed(x: x, inHead: true, t: t) { fired += 1 }
    t += 0.05
}
check(fired >= 1 && fired <= 2, "クールダウン \(fired)")

// 小さな頭幅（片道 24pt 往復）と、折り返しで一瞬外へ出ても成立すること
var s6 = MotionPure.StrokeDetector(); fired = 0; t = 0
for i in 0..<20 {
    let x = Double(i / 4 % 2 == 0 ? i % 4 : 4 - i % 4) * 8
    let briefOut = (i == 4 || i == 8)   // 折り返し点で 0.05 秒だけ端からはみ出る
    if s6.feed(x: x, inHead: !briefOut, t: t) { fired += 1 }
    t += 0.05
}
check(fired == 1, "小さな頭幅＆一瞬のはみ出しでも成立 \(fired)")

check(MotionPure.longPress >= 0.4 && MotionPure.longPress <= 1.0, "長押しの時間")
print(failed == 0 ? "OK" : "\(failed) failed")
exit(failed == 0 ? 0 : 1)
