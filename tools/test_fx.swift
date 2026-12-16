// fx レーンの純粋部分の試験。tools/test_fx.sh が PURE 部分と一緒にビルドする。件数は固定しない（キーごとに確かめる）
import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool) { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t)") } }

// ===== 案 21 なでるとハート =====
check("21 なでる 1・2 回目はハート", FxPure.strokeFx(strokesIn20s: 1) == .hearts && FxPure.strokeFx(strokesIn20s: 2) == .hearts)
check("21 3 回目は照れ（案 30）", FxPure.strokeFx(strokesIn20s: 3) == .shy)
check("21 4 回目はハートに戻る", FxPure.strokeFx(strokesIn20s: 4) == .hearts)
check("21 5 回目（遊ぶ）はキラキラ", FxPure.strokeFx(strokesIn20s: 5) == .sparkles && FxPure.strokeFx(strokesIn20s: 6) == .sparkles)
check("21 個数は乱数 0 で 2 個", FxPure.count(unit: 0) == 2)
check("21 個数は乱数 0.999 と 1.0 で 4 個（端でも 4 を超えない）", FxPure.count(unit: 0.999) == 4 && FxPure.count(unit: 1.0) == 4)
check("21 個数は範囲外・NaN でも 2〜4", [-5.0, 7.0, .nan, .infinity].allSatisfy { (2...4).contains(FxPure.count(unit: $0)) })
var seen = Set<Int>(); for i in 0..<100 { seen.insert(FxPure.count(unit: Double(i) / 100)) }
check("21 個数は 2・3・4 のどれも出る", seen == [2, 3, 4])
check("21 出してよい：ふつう", FxPure.mayShow(enabled: true, reduced: false, eco: false, concealed: false))
check("21 じっとしている（reduced）では出さない", !FxPure.mayShow(enabled: true, reduced: true, eco: false, concealed: false))
check("21 省エネでは出さない", !FxPure.mayShow(enabled: true, reduced: false, eco: true, concealed: false))
check("21 隠れている間は出さない", !FxPure.mayShow(enabled: true, reduced: false, eco: false, concealed: true))
check("21 設定オフでは出さない", !FxPure.mayShow(enabled: false, reduced: false, eco: false, concealed: false))
check("21 上がる高さは 0 で 0・1 で全部・単調に増える", FxPure.rise(p: 0, dist: 30) == 0 && FxPure.rise(p: 1, dist: 30) == 30
      && FxPure.rise(p: 0.3, dist: 30) < FxPure.rise(p: 0.6, dist: 30))
check("21 上がる高さは範囲外の p を丸める", FxPure.rise(p: -1, dist: 30) == 0 && FxPure.rise(p: 9, dist: 30) == 30)
check("21 透明度：出だしは 0・途中は 1・終わりは 0", FxPure.fade(p: 0) == 0 && FxPure.fade(p: 0.4) == 1 && FxPure.fade(p: 1) == 0)
check("21 透明度は 0〜1 に収まる", (0...100).allSatisfy { (0.0...1.0).contains(FxPure.fade(p: Double($0) / 100)) })
check("21 透明度：終わりに向けて減る", FxPure.fade(p: 0.7) > FxPure.fade(p: 0.9))
let c1 = FxPure.clamp(x: 200, y: 400, halfW: 69, height: 150, margin: 6)
check("21 はみ出さない（窓の中へ収める）", c1.x == 63 && c1.y == 144)
let c2 = FxPure.clamp(x: -200, y: -5, halfW: 69, height: 150, margin: 6)
check("21 はみ出さない（下・左）", c2.x == -63 && c2.y == 6)
check("21 収まっている点は動かさない", FxPure.clamp(x: 10, y: 80, halfW: 69, height: 150, margin: 6) == (10, 80))
check("21 上げる距離は窓の上を超えない", FxPure.riseDistance(startY: 140, height: 150, margin: 6, want: 28) == 4
      && FxPure.riseDistance(startY: 90, height: 150, margin: 6, want: 28) == 28)
check("21 上げる距離は負にならない", FxPure.riseDistance(startY: 400, height: 150, margin: 6, want: 28) == 0)

// ===== 案 22 頭の上のマーク =====
let m0 = FxPure.marks(pending: 0, quietHolding: true, sweatUntil: nil, now: 100, may: true)
check("22 預かりが 0 なら「！」は出ない", !m0.exclaim && !m0.sweat)
let m1 = FxPure.marks(pending: 2, quietHolding: true, sweatUntil: nil, now: 100, may: true)
check("22 邪魔しないモードで 1 件以上預かると「！」", m1.exclaim && !m1.sweat)
check("22 邪魔しないモードでなければ（預かりが残っていても）出さない", !FxPure.marks(pending: 2, quietHolding: false, sweatUntil: nil, now: 100, may: true).exclaim)
check("22 預かりが 0 に戻ると「！」は消える", !FxPure.marks(pending: 0, quietHolding: true, sweatUntil: nil, now: 101, may: true).exclaim)
check("22 汗は期限までは出る", FxPure.marks(pending: 0, quietHolding: false, sweatUntil: 130, now: 129.9, may: true).sweat)
check("22 汗は期限で消える", !FxPure.marks(pending: 0, quietHolding: false, sweatUntil: 130, now: 130, may: true).sweat)
check("22 汗は 30 秒", FxPure.sweatSeconds == 30)
let m2 = FxPure.marks(pending: 1, quietHolding: true, sweatUntil: 200, now: 100, may: true)
check("22 汗と「！」は同時に出せる", m2.exclaim && m2.sweat)
let m3 = FxPure.marks(pending: 1, quietHolding: true, sweatUntil: 200, now: 100, may: false)
check("22 出してはいけない（じっとしている・省エネ・隠れている）なら両方消す", !m3.exclaim && !m3.sweat)

// ===== 案 26 長い作業が終わったら紙吹雪 =====
let day = "2026-12-16"
let d0 = ConfettiLogic.decide(duration: 61, success: true, stored: nil, today: day)
check("26 61 秒の完了で出る", d0.fire && d0.next == ConfettiLogic.Day(day: day, count: 1))
check("26 ちょうど 60 秒でも出る", ConfettiLogic.decide(duration: 60, success: true, stored: nil, today: day).fire)
check("26 59.9 秒では出ない", !ConfettiLogic.decide(duration: 59.9, success: true, stored: nil, today: day).fire)
check("26 始まりが分からない（nil）では出ない", !ConfettiLogic.decide(duration: nil, success: true, stored: nil, today: day).fire)
check("26 失敗では出ない", !ConfettiLogic.decide(duration: 600, success: false, stored: nil, today: day).fire)
check("26 出なかったときは回数を増やさない", ConfettiLogic.decide(duration: 5, success: true, stored: .init(day: day, count: 3), today: day).next.count == 3)
check("26 9 回目までは出る（10 回目も出る）", ConfettiLogic.decide(duration: 90, success: true, stored: .init(day: day, count: 9), today: day).fire)
check("26 1 日 10 回まで：11 回目は出ない", !ConfettiLogic.decide(duration: 90, success: true, stored: .init(day: day, count: 10), today: day).fire)
check("26 日が変わると回数が戻る", ConfettiLogic.decide(duration: 90, success: true, stored: .init(day: "2026-12-15", count: 10), today: day).fire
      && ConfettiLogic.decide(duration: 90, success: true, stored: .init(day: "2026-12-15", count: 10), today: day).next == .init(day: day, count: 1))
check("26 負の長さ（時計が戻った）では出ない", !ConfettiLogic.decide(duration: -5, success: true, stored: nil, today: day).fire)
check("26 NaN では出ない", !ConfettiLogic.decide(duration: .nan, success: true, stored: nil, today: day).fire)
var clock = WorkClock()
clock.work("a", now: 1000)
clock.work("a", now: 1300)                                   // 5 分おきの送り直し。始まりは動かない
check("26 作業の始まりは最初の work の時刻", clock.finish("a", now: 1400) == 400)
check("26 終わったら忘れる（2 回目の完了は nil）", clock.finish("a", now: 1500) == nil)
check("26 work の無い完了は nil", clock.finish("zzz", now: 1500) == nil)
clock.work("b", now: 2000); clock.cancel("b")
check("26 idle（cancel）で忘れる", clock.finish("b", now: 2100) == nil)
clock.work("c", now: 3000)
clock.work("c", now: 3000 + 31 * 60 + 1)                     // 31 分以上あいた（アプリ側の 30 分の掃除で消えていた）→ 新しい作業
check("26 長くあいた work は新しい作業として数え直す", clock.finish("c", now: 3000 + 31 * 60 + 11) == 10)
clock.work("d", now: 10); clock.work("e", now: 20)
check("26 セッションごとに別（d と e）", clock.finish("e", now: 100) == 80 && clock.finish("d", now: 100) == 90)
// 確認待ち（waiting）の時間は、作業が続いた時間に入れない（査読 F9）
clock.work("w1", now: 5000); clock.waiting("w1", now: 5005)                     // 5 秒働いて、許可待ち
check("26 許可待ちが 2 分続いたあとの完了：動いていたのは 5 秒（待った時間は入れない）", clock.finish("w1", now: 5125) == 5)
check("26 （その長さでは紙吹雪は出ない）", !ConfettiLogic.decide(duration: 5, success: true, stored: nil, today: day).fire)
clock.work("w2", now: 6000); clock.waiting("w2", now: 6040); clock.waiting("w2", now: 6070)   // 待ち始めは最初の waiting（送り直しで動かない）
clock.work("w2", now: 6100)                                                       // 許可が出て再開（60 秒待った）
check("26 待ちが解けて続けた作業は足す（40 秒 + 20 秒）", clock.finish("w2", now: 6120) == 60)
clock.work("w3", now: 7000); clock.waiting("w3", now: 7010); clock.work("w3", now: 7110); clock.waiting("w3", now: 7130); clock.work("w3", now: 7230)
check("26 待ちを何度はさんでも、動いた時間だけを足す（10 + 20 + 10 秒）", clock.finish("w3", now: 7240) == 40)
clock.waiting("nowork", now: 8000)
check("26 work の無い waiting は覚えない（完了は nil）", clock.finish("nowork", now: 8100) == nil && clock.count <= WorkClock.maxEntries)
clock.work("w4", now: 9000)
check("26 待たずに続けた作業は今まで通り（始まりから完了まで）", clock.finish("w4", now: 9075) == 75)
clock.work("w5", now: 9500); clock.waiting("w5", now: 9510)
check("26 31 分以上待ったあとの完了は長さが分からない（nil）", clock.finish("w5", now: 9510 + 31 * 60 + 1) == nil)
for i in 0..<200 { clock.work("s\(i)", now: Double(i)) }
check("26 覚える数に上限がある（古いものから捨てる）", clock.count <= WorkClock.maxEntries)

// ===== 案 27 頭の位置（小物を頭の上に置くための、絵からの計測。足もとの footGap と逆向き）=====
func sheetAlpha(w: Int, h: Int, dots: [(Int, Int, UInt8)]) -> [UInt8] {
    var a = [UInt8](repeating: 0, count: w * h)
    for (x, y, v) in dots { a[y * w + x] = v }
    return a
}
let h1 = HeadPure.measure(alpha: sheetAlpha(w: 10, h: 10, dots: [(3, 2, 255)]), width: 10, x0: 0, y0: 0, cellW: 10, cellH: 10)
check("27 頭：てっぺんの位置と左右の中心", h1.found && h1.gap == 0.2 && h1.x == 0.35)
let h2 = HeadPure.measure(alpha: sheetAlpha(w: 10, h: 10, dots: []), width: 10, x0: 0, y0: 0, cellW: 10, cellH: 10)
check("27 頭：空のコマは見つからない（既定の位置）", !h2.found && h2.gap == HeadPure.defaultHead.gap && h2.x == 0.5)
let h3 = HeadPure.measure(alpha: sheetAlpha(w: 20, h: 20, dots: [(13, 14, 200)]), width: 20, x0: 10, y0: 10, cellW: 10, cellH: 10)
check("27 頭：2 つ目のコマ（x0・y0 のずれ）", h3.found && h3.gap == 0.4 && h3.x == 0.35)
check("27 頭：別のコマの画素は数えない", !HeadPure.measure(alpha: sheetAlpha(w: 20, h: 10, dots: [(3, 2, 255)]), width: 20, x0: 10, y0: 0, cellW: 10, cellH: 10).found)
check("27 頭：しきい値（40 は透明扱い・41 は不透明）",
      !HeadPure.measure(alpha: sheetAlpha(w: 10, h: 10, dots: [(3, 2, 40)]), width: 10, x0: 0, y0: 0, cellW: 10, cellH: 10).found
      && HeadPure.measure(alpha: sheetAlpha(w: 10, h: 10, dots: [(3, 2, 41)]), width: 10, x0: 0, y0: 0, cellW: 10, cellH: 10).found)
var band = sheetAlpha(w: 10, h: 10, dots: [(2, 2, 255), (3, 2, 255), (4, 2, 255)])
for x in 2...8 { band[3 * 10 + x] = 255 }
for x in 0..<10 { band[6 * 10 + x] = 255 }                // もっと下の幅広い行（髪の広がり）は中心に影響しない
let h4 = HeadPure.measure(alpha: band, width: 10, x0: 0, y0: 0, cellW: 10, cellH: 10)
check("27 頭：てっぺん付近の 2 行だけで中心を出す（0.49）", h4.gap == 0.2 && abs(h4.x - 0.49) < 1e-9)
check("27 頭：配列が足りない・大きさが 0 なら既定の位置（落ちない）",
      !HeadPure.measure(alpha: [0, 0], width: 10, x0: 0, y0: 0, cellW: 10, cellH: 10).found
      && !HeadPure.measure(alpha: [], width: 0, x0: 0, y0: 0, cellW: 0, cellH: 0).found
      && !HeadPure.measure(alpha: sheetAlpha(w: 10, h: 10, dots: [(3, 2, 255)]), width: 10, x0: 5, y0: 0, cellW: 10, cellH: 10).found)

// ===== 案 27 季節の小物（日付 → 小物。境目の日）=====
let seasonCases: [(Int, Int, SeasonLogic.Prop)] = [
    (11, 30, .none), (12, 1, .santaHat), (12, 15, .santaHat), (12, 25, .santaHat), (12, 26, .shimenawa), (12, 31, .shimenawa),
    (1, 1, .shimenawa), (1, 7, .shimenawa), (1, 8, .none), (2, 14, .none), (3, 20, .none), (7, 7, .none), (10, 31, .none)]
for (m, d, want) in seasonCases { check("27 \(m)/\(d) → \(want)", SeasonLogic.prop(month: m, day: d) == want) }
check("27 ありえない日付は何も出さない（13 月・0 日・2/30）", SeasonLogic.prop(month: 13, day: 1) == .none && SeasonLogic.prop(month: 12, day: 0) == .none && SeasonLogic.prop(month: 2, day: 30) == .none)
let petalCases: [(Int, Int, Bool)] = [(3, 19, false), (3, 20, true), (3, 31, true), (4, 1, true), (4, 15, true), (4, 16, false), (12, 25, false), (1, 1, false)]
for (m, d, want) in petalCases { check("27 桜 \(m)/\(d) → \(want)", SeasonLogic.petals(month: m, day: d) == want) }
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
let dec25 = cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 23, minute: 59))!
let dec26 = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 0, minute: 0))!
check("27 Date からも引ける（12/25 23:59 は帽子・12/26 0:00 はしめ飾り）", SeasonLogic.prop(on: dec25, calendar: cal) == .santaHat && SeasonLogic.prop(on: dec26, calendar: cal) == .shimenawa)
check("27 設定オフなら出さない", SeasonLogic.shown(prop: .santaHat, enabled: false, may: true) == .none)
check("27 出してはいけない（じっとしている・省エネ・隠れている）なら出さない", SeasonLogic.shown(prop: .santaHat, enabled: true, may: false) == .none)
check("27 設定オン・出してよいなら小物のまま", SeasonLogic.shown(prop: .shimenawa, enabled: true, may: true) == .shimenawa)
check("27 花びらは 1 枚か 2 枚", SeasonLogic.petalCount(unit: 0) == 1 && SeasonLogic.petalCount(unit: 0.49) == 1 && SeasonLogic.petalCount(unit: 0.5) == 2 && SeasonLogic.petalCount(unit: 1) == 2 && SeasonLogic.petalCount(unit: .nan) == 1)
check("27 花びらの間隔は 45〜75 秒（1 分に 1 回ほど）", SeasonLogic.petalGap(unit: 0) == 45 && SeasonLogic.petalGap(unit: 1) == 75 && SeasonLogic.petalGap(unit: 0.5) == 60 && SeasonLogic.petalGap(unit: 9) == 75)
check("27 花びら：まだ出していなければ最初の見直しで出る", SeasonLogic.petalDue(last: nil, now: 100, gap: 60))
check("27 花びら：間隔が来るまでは出ない（59.9 秒）・来たら出る（60 秒）", !SeasonLogic.petalDue(last: 100, now: 159.9, gap: 60) && SeasonLogic.petalDue(last: 100, now: 160, gap: 60))
check("27 花びら：時計が戻ったら出さない", !SeasonLogic.petalDue(last: 100, now: 50, gap: 60))
// 帽子の置き方（頭のてっぺんから、窓の上を超えない高さへ）
check("27 帽子の底の高さ：頭のてっぺんより少し下（かぶせる）", SeasonLogic.hatBase(headY: 121, hatH: 22, height: 150, margin: 2, sink: 7, maxLower: 30) == 114)
check("27 帽子の底の高さ：窓の上を超えるなら下げて収める", SeasonLogic.hatBase(headY: 145, hatH: 22, height: 150, margin: 2, sink: 7, maxLower: 30) == 126)
check("27 帽子の底の高さ：下へ行き過ぎない（0 未満にしない）", SeasonLogic.hatBase(headY: 5, hatH: 200, height: 150, margin: 2, sink: 7, maxLower: 8) == 0)
check("27 帽子の底の高さ：下げるのは maxLower まで（顔にかぶせない。窓の上が少し切れるほうを選ぶ）", SeasonLogic.hatBase(headY: 145, hatH: 22, height: 150, margin: 2, sink: 7, maxLower: 8) == 130)

// 帽子の大きさと、かぶせる深さ（監督の目視：大きすぎて頭の上に浮いていた → 以前の 6〜7 割・白い縁を髪のてっぺんより頭の高さの 1〜2 割下げる）
check("27 帽子の大きさは以前の 6〜7 割", SeasonLogic.hatScale >= 0.6 && SeasonLogic.hatScale <= 0.7)
check("27 白い縁（中ほどの上端）は髪のてっぺんより、頭の高さの 1〜2 割だけ下", SeasonLogic.hatBrimDrop / SeasonLogic.headHeightRef >= 0.1 && SeasonLogic.hatBrimDrop / SeasonLogic.headHeightRef <= 0.2)
check("27 底の高さ + 縁の上端 = 頭のてっぺん − 下げ幅（頭のてっぺんが窓の中ほどのコマ）",
      abs(SeasonLogic.hatBase(headY: 121, hatH: 30, height: 150, margin: 1, sink: SeasonLogic.hatSink, maxLower: 8) + SeasonLogic.hatBrimTop * SeasonLogic.hatScale - (121 - SeasonLogic.hatBrimDrop)) < 1e-9)
check("27 窓の上に収まらないコマでも、縁は髪のてっぺんより上に出ない（下げるだけ）",
      SeasonLogic.hatBase(headY: 147, hatH: 30, height: 150, margin: 1, sink: SeasonLogic.hatSink, maxLower: 8) + SeasonLogic.hatBrimTop * SeasonLogic.hatScale <= 147 - SeasonLogic.hatBrimDrop + 1e-9)
// しめ飾りは、窓の上に収まらないコマ（頭が窓のてっぺんに近い＝跳ぶ）では紙垂を出さない（下げて収めると、紙垂が前髪にかかるため）
check("27 収まるコマ：頭のてっぺん 121・窓の高さ 150・輪の中心を 7 下げ・上まで 25 → 121 − 7 + 25 = 139 ≤ 149 で収まる", SeasonLogic.fitsAbove(headY: 121, hatH: 25, height: 150, margin: 1, sink: 7))
check("27 収まらないコマ（跳ぶ）：頭のてっぺん 140 → 140 − 7 + 25 = 158 > 149 で収まらない", !SeasonLogic.fitsAbove(headY: 140, hatH: 25, height: 150, margin: 1, sink: 7))
check("27 ちょうど収まる境目（149）は収まる・0.5 上は収まらない", SeasonLogic.fitsAbove(headY: 131, hatH: 25, height: 150, margin: 1, sink: 7) && !SeasonLogic.fitsAbove(headY: 131.5, hatH: 25, height: 150, margin: 1, sink: 7))
// 動かない小物（帽子・しめ飾り）は、じっとしている・省エネでも出す。動く桜の花びら（mayShow）は出さない
check("27 動かない小物：ふつう・じっとしている・省エネでも出す（mayShowStatic は reduced・eco を見ない）", FxPure.mayShowStatic(enabled: true, concealed: false))
check("27 動かない小物：設定オフ・隠れている間は出さない", !FxPure.mayShowStatic(enabled: false, concealed: false) && !FxPure.mayShowStatic(enabled: true, concealed: true))
check("27 動く飾りは今まで通り、じっとしている・省エネでは出さない", !FxPure.mayShow(enabled: true, reduced: true, eco: false, concealed: false) && !FxPure.mayShow(enabled: true, reduced: false, eco: true, concealed: false))

// ===== 案 25 音楽が鳴ると揺れる（いつ始め・止め・休むか）=====
var ms = MusicLogic.State()
func mstep(_ running: Bool, _ t: Double, blocked: Bool = false) -> MusicLogic.Action { MusicLogic.step(&ms, running: running, blocked: blocked, now: t) }
check("25 鳴り始めてすぐは何もしない（0 秒・29.9 秒）", mstep(true, 0) == .none && mstep(true, 29.9) == .none)
check("25 30 秒続いたら揺れ始める", mstep(true, 30) == .start && ms.swayStart == 30)
check("25 揺れている間は何も起こさない", mstep(true, 60) == .none && mstep(true, 120) == .none)
check("25 3 分（180 秒）で止める", mstep(true, 209.9) == .none && mstep(true, 210) == .stop && ms.swayStart == nil)
check("25 止めたあと 30 分は始めない（鳴り続けていても）", mstep(true, 211) == .none && mstep(true, 210 + 1799) == .none)
check("25 30 分たつと（鳴り続けていれば）また揺れる", mstep(true, 210 + 1800) == .start)
ms = MusicLogic.State()
_ = mstep(true, 0); _ = mstep(true, 30)
check("25 音が止まったら揺れを止める", mstep(false, 50) == .stop && ms.since == nil && ms.swayStart == nil)
check("25 音が止まっただけでは休みにしない（すぐ鳴らし直せば 30 秒後にまた揺れる）", mstep(true, 60) == .none && mstep(true, 90) == .start)
ms = MusicLogic.State()
_ = mstep(true, 0)
check("25 揺れてはいけない場面（blocked）では始めない", mstep(true, 40, blocked: true) == .none)
check("25 場面が終われば、鳴り続けているぶんで始める", mstep(true, 45) == .start)
check("25 揺れている最中に blocked になったら止める", mstep(true, 50, blocked: true) == .stop)
check("25 blocked が終わったら続きから（5 秒揺れたぶんは数える）", mstep(true, 60) == .start && ms.used == 5)
check("25 使った時間を足して 3 分で止める（5 + 175）", mstep(true, 60 + 174) == .none && mstep(true, 60 + 175) == .stop)
ms = MusicLogic.State()
_ = mstep(true, 0); _ = mstep(true, 30); _ = mstep(true, 210)         // 休みに入る
check("25 休みの間に音が止まって鳴り直しても、休みは続く", mstep(false, 300) == .none && mstep(true, 310) == .none && mstep(true, 400) == .none)
ms = MusicLogic.State()
_ = mstep(true, 1000)
check("25 時計が戻ったら数え直す（始まりより前の時刻）", mstep(true, 900) == .none && ms.since == 900)
ms = MusicLogic.State()
check("25 短くした限度でも同じ動き（試験用：1 秒で始め・2 秒で止め・3 秒休む）",
      MusicLogic.step(&ms, running: true, blocked: false, now: 0, startAfter: 1, maxRun: 2, rest: 3) == .none
      && MusicLogic.step(&ms, running: true, blocked: false, now: 1, startAfter: 1, maxRun: 2, rest: 3) == .start
      && MusicLogic.step(&ms, running: true, blocked: false, now: 3, startAfter: 1, maxRun: 2, rest: 3) == .stop
      && MusicLogic.step(&ms, running: true, blocked: false, now: 5.9, startAfter: 1, maxRun: 2, rest: 3) == .none
      && MusicLogic.step(&ms, running: true, blocked: false, now: 6, startAfter: 1, maxRun: 2, rest: 3) == .start)
check("25 既定は 30 秒・3 分・30 分・1 秒に 2 拍", MusicLogic.startAfter == 30 && MusicLogic.maxRun == 180 && MusicLogic.rest == 1800 && MusicLogic.beatsPerSecond == 2)
check("25 揺れの角度は ±上限・1 周は 1 秒（2 拍）", abs(MusicLogic.angle(t: 0.25, amp: 0.05) - 0.05) < 1e-12 && abs(MusicLogic.angle(t: 0.75, amp: 0.05) + 0.05) < 1e-12 && abs(MusicLogic.angle(t: 1.0, amp: 0.05)) < 1e-12)
check("25 次の ♪ までは 2.5〜4.5 秒", MusicLogic.noteGap(unit: 0) == 2.5 && MusicLogic.noteGap(unit: 1) == 4.5 && MusicLogic.noteGap(unit: .nan) == 2.5)

// 揺れてはいけない場面（Music の blockedNow の判断。条件を 1 つずつ与えて「止まる」ことを確かめる＝査読 F5）
let situationKeys: [(String, WritableKeyPath<MusicLogic.Situation, Bool>)] = [
    ("出してはいけない（設定オフ・じっとしている・省エネ・隠れている）", \.notAllowed), ("邪魔しないモードで預かり中", \.quietHolding), ("通話中", \.inCall),
    ("作業中", \.hasWork), ("確認待ち", \.hasWaiting), ("ポモドーロの集中", \.pomodoroFocus), ("待機以外の動き", \.restBusy), ("チャット中", \.chatBusy),
    ("眠っている", \.sleeping), ("離席で眠っている", \.awayAsleep), ("散歩中", \.strolling), ("歩き", \.walking), ("窓へ移動中", \.perchFlight),
    ("つかまれている", \.dragging), ("押されている", \.pressed), ("投げて飛んでいる・傾きを戻している", \.tossing), ("マイク・カメラが使用中", \.micInUse)]
check("25 何の条件も無ければ止めない", !MusicLogic.Situation.calm.blocked)
for (name, kp) in situationKeys {
    var one = MusicLogic.Situation.calm; one[keyPath: kp] = true
    check("25 止める条件：\(name)（これ 1 つだけでも止まる）", one.blocked)
    var others = MusicLogic.Situation(notAllowed: true, quietHolding: true, inCall: true, hasWork: true, hasWaiting: true, pomodoroFocus: true, restBusy: true, chatBusy: true,
                                      sleeping: true, awayAsleep: true, strolling: true, walking: true, perchFlight: true, dragging: true, pressed: true, tossing: true, micInUse: true)
    others[keyPath: kp] = false
    check("25 止める条件：\(name) 以外が 1 つでもあれば止まる", others.blocked)
}
check("25 条件の一覧が、構造体のすべての項目を覆っている（足した項目を試験し忘れない）", Mirror(reflecting: MusicLogic.Situation.calm).children.count == situationKeys.count)
// マイク・カメラが使用中なら、通話の判定（45 秒）を待たずに始めない・止める（査読 F2）
ms = MusicLogic.State()
var startedInCall = false, startedNoGuard = false
var onCall = MusicLogic.Situation.calm; onCall.micInUse = true
for t in stride(from: 0.0, through: 120, by: 5) { if mstep(true, t, blocked: onCall.blocked) == .start { startedInCall = true } }
ms = MusicLogic.State()
for t in stride(from: 0.0, through: 120, by: 5) { if mstep(true, t) == .start { startedNoGuard = true } }
check("25 通話のはじめ（出力もマイクも使用中）は 120 秒たっても始めない", !startedInCall)
check("25 （対照）マイクを見なければ 30 秒で始めてしまう＝この試験は効いている", startedNoGuard)
ms = MusicLogic.State()
_ = mstep(true, 0); _ = mstep(true, 30)
check("25 揺れている最中にマイクが使われたら止める（使った 3 秒は数える）", mstep(true, 33, blocked: true) == .stop && ms.used == 3)
check("25 マイクが空いたら、鳴り続けているぶんですぐ揺れる", mstep(true, 40) == .start)

// ===== 案 30 照れ・びっくりの表情（表情の絵の形の判定・代わりの飾り）=====
let shapeCases: [(Int, Int, Int?, Int?)] = [
    (1536, 416, 8, 1), (3072, 832, 8, 2), (3072, 416, 16, 1), (6144, 832, 16, 2),          // 8/16 コマ × 2 行、1 倍・2 倍
    (1536, 1872, nil, nil), (3072, 3744, nil, nil), (6144, 3744, nil, nil),                 // 本体のシート（9 行・11 行）は表情の絵ではない
    (1536, 415, nil, nil), (1535, 416, nil, nil), (1536, 832, nil, nil), (3072, 416 + 208, nil, nil),
    (0, 0, nil, nil), (-1536, 416, nil, nil), (192 * 12, 416, nil, nil), (192 * 8, 208 * 3, nil, nil)]
for (w, h, c, s) in shapeCases {
    let got = FacesPure.shape(width: w, height: h)
    check("30 形 \(w)×\(h) → \(c.map { "\($0) コマ・\(s!) 倍" } ?? "合わない")", got?.cols == c && got?.scale == s)
}
check("30 表情の絵のファイル名（sheet.webp → sheet.faces.webp / .png）", FacesPure.candidates(sheetFile: "sheet.webp") == ["sheet.faces.webp", "sheet.faces.png"])
check("30 表情の絵のファイル名（名前に . が入っていても最後の拡張子だけ外す）", FacesPure.candidates(sheetFile: "my.char.png") == ["my.char.faces.webp", "my.char.faces.png"])
check("30 表情の絵のファイル名（日本語）", FacesPure.candidates(sheetFile: "かおり.webp") == ["かおり.faces.webp", "かおり.faces.png"])
check("30 コマ：0 秒で先頭・半分で中ほど・終わりで最後", FacesPure.frame(p: 0, cols: 8) == 0 && FacesPure.frame(p: 0.5, cols: 8) == 4 && FacesPure.frame(p: 1, cols: 8) == 7 && FacesPure.frame(p: 0.5, cols: 16) == 8)
check("30 コマ：範囲外・NaN・0 列でも落ちない", FacesPure.frame(p: -3, cols: 8) == 0 && FacesPure.frame(p: 9, cols: 8) == 7 && FacesPure.frame(p: .nan, cols: 8) == 0 && FacesPure.frame(p: 0.5, cols: 0) == 0)
check("30 コマ：1 秒のあいだ 8 コマすべてを順に出す", Set((0..<100).map { FacesPure.frame(p: Double($0) / 100, cols: 8) }) == Set(0..<8))
check("30 続けて出さない（2.5 秒あける）", FacesPure.ready(last: nil, now: 10) && !FacesPure.ready(last: 10, now: 12.4) && FacesPure.ready(last: 10, now: 12.5) && !FacesPure.ready(last: 10, now: 5))
check("30 行は照れ 0・びっくり 1", FacesPure.Kind.shy.rawValue == 0 && FacesPure.Kind.startled.rawValue == 1 && FacesPure.rows == 2)
let ck = FacesPure.cheeks(headX: 6, headY: 121, width: 138, height: 150)
check("30 頬：頭の中心の左右に 1 つずつ（対称）", abs((ck.left.x + ck.right.x) / 2 - 6) < 1e-9 && ck.left.x < 6 && ck.right.x > 6)
check("30 頬：頭のてっぺんより下（顔の高さ）・同じ高さ", ck.left.y < 121 && ck.left.y > 121 - 60 && ck.left.y == ck.right.y)
check("30 頬：大きさは小さい（窓の幅の 1 割・高さの 6% 以下）", ck.w <= 138 * 0.11 && ck.h <= 150 * 0.06 && ck.w > ck.h)
check("30 頬：左右の間は顔の幅の目安（窓の幅の 0.17 倍）", abs((ck.right.x - ck.left.x) - 138 * 0.17) < 1e-9)
check("30 揺れ：始めと終わりは 0・最大は上限以内", FacesPure.shakeAngle(p: 0) == 0 && abs(FacesPure.shakeAngle(p: 1)) < 1e-12 && (0...100).allSatisfy { abs(FacesPure.shakeAngle(p: Double($0) / 100)) <= 0.05 })
check("30 揺れ：右にも左にも傾く（2 往復）", (0...100).contains { FacesPure.shakeAngle(p: Double($0) / 100) > 0.02 } && (0...100).contains { FacesPure.shakeAngle(p: Double($0) / 100) < -0.02 })
check("30 跳ね：0 → peak → 0", FacesPure.hop(p: 0, peak: 9) == 0 && abs(FacesPure.hop(p: 0.5, peak: 9) - 9) < 1e-9 && abs(FacesPure.hop(p: 1, peak: 9)) < 1e-9 && FacesPure.hop(p: 7, peak: 9) < 1e-9)
check("30 ほぼ 1 秒", FacesPure.seconds == 1.0)

print("ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
