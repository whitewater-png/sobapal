// perf レーンの純粋部分の試験（tools/test_perf.sh から実行）
import Foundation

var failed = 0, total = 0
func check(_ c: Bool, _ m: String, line: Int = #line) { total += 1; if !c { failed += 1; print("FAIL(\(line)): \(m)") } }

// ---- 案 6 電池のときも省エネ ----
check(MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false, onBattery: true, batterySetting: true), "電池で、電池設定オンなら省エネ")
check(!MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false, onBattery: true, batterySetting: false), "電池でも、電池設定オフなら省エネにしない")
check(!MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false, onBattery: false, batterySetting: true), "電源につながっていれば省エネにしない")
check(!MotionPure.ecoActive(setting: false, lowPower: true, thermalHigh: true, onBattery: true, batterySetting: true), "省エネ（自動）がオフなら、電池でも低電力でも省エネにしない")
check(MotionPure.ecoActive(setting: true, lowPower: true, thermalHigh: false, onBattery: false, batterySetting: false), "低電力モードは今まで通り")
check(MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: true, onBattery: false, batterySetting: false), "高温は今まで通り")
check(MotionPure.ecoActive(setting: true, lowPower: true, thermalHigh: false), "引数を省くと今までの呼び方と同じ（低電力）")
check(!MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false), "引数を省くと電池は見ない")
check(PowerPure.onBattery(providingType: "Battery Power"), "Battery Power は電池")
check(!PowerPure.onBattery(providingType: "AC Power"), "AC Power は電池ではない")
check(!PowerPure.onBattery(providingType: "UPS Power"), "UPS Power は電池ではない扱い")
check(!PowerPure.onBattery(providingType: nil), "取れなかったときは電源につながっている扱い")
check(!PowerPure.onBattery(providingType: "battery power") && !PowerPure.onBattery(providingType: ""), "知らない文字列は電源扱い")
// 描く回数の値は変えない
check(MotionPure.fps(active: false, eco: false) == 20 && MotionPure.fps(active: false, eco: true) == 15
      && MotionPure.fps(active: true, eco: false) == 60 && MotionPure.fps(active: true, eco: true) == 30, "描く回数 20/15/60/30 のまま")

// ---- 案 4 縮めた絵の保存 ----
// キー：16 文字の 16 進。起動のたびに同じ（FNV-1a の値を Python で別に計算して照合）
check(SheetCachePure.key(path: "/a/b.webp", size: 123, mtimeMs: 456, cellH: 300) == "70a281c42b7726d5", "キーの既知の値（別実装と一致）")
check(SheetCachePure.key(path: "/Users/ryo/x/sheet16.webp", size: 7575850, mtimeMs: 1765850000000, cellH: 300) == "bfef4f3bbd785888", "キーの既知の値 2")
let k0 = SheetCachePure.key(path: "/a/b.webp", size: 123, mtimeMs: 456, cellH: 300)
check(k0.count == 16 && k0.allSatisfy { "0123456789abcdef".contains($0) }, "キーは 16 文字の 16 進")
check(k0 == SheetCachePure.key(path: "/a/b.webp", size: 123, mtimeMs: 456, cellH: 300), "同じ材料なら同じキー")
let variants = [SheetCachePure.key(path: "/a/c.webp", size: 123, mtimeMs: 456, cellH: 300), SheetCachePure.key(path: "/a/b.webp", size: 124, mtimeMs: 456, cellH: 300),
                SheetCachePure.key(path: "/a/b.webp", size: 123, mtimeMs: 457, cellH: 300), SheetCachePure.key(path: "/a/b.webp", size: 123, mtimeMs: 456, cellH: 400),
                SheetCachePure.key(path: "/a/b.webp", size: 123, mtimeMs: 456, cellH: 300, version: 2)]
check(Set(variants + [k0]).count == 6, "パス・大きさ・更新日時・セルの高さ・版のどれが変わってもキーが変わる")
check(SheetCachePure.key(path: "", size: 0, mtimeMs: 0, cellH: 0).count == 16, "空でも 16 文字（先頭の 0 を詰める）")

// チェックサム（途中で切れた・壊れた PNG を見分ける）
let blob = Data((0..<10_000).map { UInt8(($0 &* 31 &+ 7) & 0xff) })
let sum0 = SheetCachePure.checksum(blob)
check(sum0.count == 16 && sum0 == SheetCachePure.checksum(blob), "チェックサムは 16 文字で、同じデータなら同じ")
check(SheetCachePure.checksum(Data()) == SheetCachePure.checksum(Data()) && SheetCachePure.checksum(Data()).count == 16, "空でも 16 文字")
var flips = 0
for i in stride(from: 0, to: blob.count, by: 97) { var d = blob; d[i] ^= 0x01; if SheetCachePure.checksum(d) != sum0 { flips += 1 } }
check(flips == (0..<blob.count).filter { $0 % 97 == 0 }.count, "どの場所の 1 ビットの違いでも変わる（\(flips) 個）")
check(SheetCachePure.checksum(blob.prefix(blob.count / 3)) != sum0 && SheetCachePure.checksum(blob.prefix(blob.count - 1)) != sum0, "途中で切れていれば変わる")
check(SheetCachePure.checksum(blob + [0]) != sum0 && SheetCachePure.checksum(Data(repeating: 0, count: 8)) != SheetCachePure.checksum(Data(repeating: 0, count: 16)), "長さが違えば変わる（0 だけでも）")
check(SheetCachePure.checksum(Data([1, 2, 3])) != SheetCachePure.checksum(Data([1, 2, 4])), "8 バイトに満たない端数も効く")

// 検算
let meta = SheetMeta(version: SheetCachePure.version, cols: 16, rows: 11, width: 4432, height: 3300, cellW: 277, cellH: 300, srcPath: "/a/b.webp", srcSize: 123, srcMtimeMs: 456)
let rec = SheetRecord(meta: meta, pngBytes: blob.count, pngSum: sum0)
func ok(_ r: SheetRecord, w: Int = 4432, h: Int = 3300, bytes: Int = blob.count, sum: String = sum0, expect: SheetMeta = meta) -> Bool {
    SheetCachePure.matches(r, expect: expect, imageWidth: w, imageHeight: h, fileBytes: bytes, fileSum: sum)
}
check(ok(rec), "全部合えば使う")
check(!ok(rec, w: 4431), "幅が 1 違えば捨てる")
check(!ok(rec, h: 3301), "高さが 1 違えば捨てる")
check(!ok(rec, bytes: blob.count - 1), "PNG の大きさが違えば捨てる")
check(!ok(rec, sum: SheetCachePure.checksum(blob.prefix(100))), "PNG のチェックサムが違えば捨てる")
var r2 = rec; r2.pngBytes += 1; check(!ok(r2), "保存してあった大きさが違えば捨てる")
var r3 = rec; r3.pngSum = "0000000000000000"; check(!ok(r3), "保存してあったチェックサムが違えば捨てる")
let mutated: [SheetMeta] = [{ var x = meta; x.cols = 8; return x }(), { var x = meta; x.rows = 9; return x }(), { var x = meta; x.width = 4431; return x }(),
               { var x = meta; x.height = 3299; return x }(), { var x = meta; x.cellW = 276; return x }(), { var x = meta; x.cellH = 299; return x }(),
               { var x = meta; x.srcPath = "/a/c.webp"; return x }(), { var x = meta; x.srcSize = 124; return x }(), { var x = meta; x.srcMtimeMs = 457; return x }(),
               { var x = meta; x.version = 0; return x }()]
for (i, m) in mutated.enumerated() {
    var r = rec; r.meta = m
    check(!ok(r), "保存の情報が 1 つ違えば捨てる #\(i)")
}
var bad = meta; bad.cols = 12; bad.width = 277 * 12
check(!ok(SheetRecord(meta: bad, pngBytes: blob.count, pngSum: sum0), w: bad.width, h: bad.height, expect: bad), "列の数が 8・16 以外は使わない")
var bad2 = meta; bad2.width = 4000
check(!ok(SheetRecord(meta: bad2, pngBytes: blob.count, pngSum: sum0), w: 4000, h: 3300, expect: bad2), "幅が セル幅×列数 と合わなければ使わない")
let meta8 = SheetMeta(version: SheetCachePure.version, cols: 8, rows: 9, width: 2216, height: 2700, cellW: 277, cellH: 300, srcPath: "/s.webp", srcSize: 1, srcMtimeMs: 2)
check(ok(SheetRecord(meta: meta8, pngBytes: blob.count, pngSum: sum0), w: 2216, h: 2700, expect: meta8), "8 列 9 行も使える")
let enc = try! JSONEncoder().encode(rec), dec = try! JSONDecoder().decode(SheetRecord.self, from: enc)
check(dec == rec, "情報は JSON に書いて読み戻せる")

// 自分のファイルの名前だけ（これ以外は消さない）
for n in ["0123456789abcdef.png", "0123456789abcdef.json", "0123456789abcdef.png.tmp", "0123456789abcdef.json.tmp"] { check(SheetCachePure.isCacheName(n), "自分の名前 \(n)") }
for n in ["abc.png", "0123456789abcde.png", "0123456789abcdef0.png", "0123456789ABCDEF.png", "0123456789abcdef.txt", "0123456789abcdef", "0123456789abcdef.png.bak",
          "0123456789abcdef.png.tmp.tmp", ".DS_Store", "notes.json", "../0123456789abcdef.png", "0123456789abcdeg.png", ""] {
    check(!SheetCachePure.isCacheName(n), "他人の名前は触らない「\(n)」")
}

// 古いものから 8 個まで
let es = (0..<10).map { (key: "k\($0)", modified: Double($0)) }
check(SheetCachePure.evictions(entries: es, keep: 8) == ["k0", "k1"], "10 個なら古い 2 つを消す")
check(SheetCachePure.evictions(entries: es.reversed(), keep: 8) == ["k0", "k1"], "並び順に関係なく日時で決める")
check(SheetCachePure.evictions(entries: Array(es.prefix(8)), keep: 8).isEmpty, "ちょうど 8 個なら消さない")
check(SheetCachePure.evictions(entries: [], keep: 8).isEmpty, "空なら何もしない")
check(SheetCachePure.evictions(entries: es, keep: 8, protect: "k0") == ["k1", "k2"], "いま作ったものは消さない")
check(SheetCachePure.evictions(entries: es, keep: 0, protect: nil).count == 10, "keep 0 なら全部")
check(SheetCachePure.maxFiles == 8, "最大 8 個")

// ---- 案 5 クリック判定を縦横半分・1 画素 1 ビットに ----
func opaqueOld(_ a: [UInt8], _ w: Int, _ h: Int, _ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < w && y < h && a[y * w + x] > 40 }
// しきい値：40 は透明、41 は不透明（今までと同じ）
check(!HitMask(alpha: [40, 0, 0, 0], width: 2, height: 2).hit(x: 0, y: 0) && HitMask(alpha: [41, 0, 0, 0], width: 2, height: 2).hit(x: 0, y: 0), "40 は透明・41 は不透明")
// 2×2 のうち 1 画素でも不透明なら、その 4 画素とも当たり（OR）
let m22 = HitMask(alpha: [0, 0, 0, 200], width: 2, height: 2)
check((0..<2).allSatisfy { y in (0..<2).allSatisfy { x in m22.hit(x: x, y: y) } }, "2×2 のうち 1 画素でも不透明なら 4 画素とも当たり")
check(!HitMask(alpha: [0, 0, 0, 0], width: 2, height: 2).hit(x: 1, y: 1), "全部透明なら当たらない")
// 範囲の外
check(!m22.hit(x: -1, y: 0) && !m22.hit(x: 0, y: -1) && !m22.hit(x: 2, y: 0) && !m22.hit(x: 0, y: 2) && !m22.hit(x: Int.max, y: 0), "範囲の外は当たらない")
check(HitMask(alpha: [], width: 0, height: 0).byteCount == 0 && !HitMask(alpha: [], width: 0, height: 0).hit(x: 0, y: 0), "大きさ 0 でも落ちない")
// 奇数の大きさ・端・64 ビットの境目：ランダムな絵で「2×2 の OR」と全部の点で一致
var seed: UInt64 = 88172645463325252
func rnd() -> UInt64 { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return seed }
var orMismatch = 0, orChecked = 0
for (w, h) in [(1, 1), (1, 7), (7, 1), (3, 3), (7, 5), (8, 8), (9, 9), (127, 129), (128, 128), (129, 127), (130, 66), (277, 300)] {
    let a = (0..<(w * h)).map { _ in rnd() % 5 == 0 ? UInt8(truncatingIfNeeded: rnd()) : 0 }
    let m = HitMask(alpha: a, width: w, height: h)
    for y in 0..<h { for x in 0..<w {
        var any = false
        for yy in (y & ~1)...min((y & ~1) + 1, h - 1) { for xx in (x & ~1)...min((x & ~1) + 1, w - 1) { if a[yy * w + xx] > 40 { any = true } } }
        orChecked += 1; if m.hit(x: x, y: y) != any { orMismatch += 1 }
    } }
    check(m.byteCount == ((w + 1) / 2 * ((h + 1) / 2) + 63) / 64 * 8, "持つバイト数 \(w)×\(h)")
}
check(orMismatch == 0, "ランダムな絵 12 通り・\(orChecked) 点で「2×2 の OR」と一致（不一致 \(orMismatch)）")
// 古い判定との比較：円（輪郭がなめらかな絵）。当たりが増えるだけで減らず、違うのは輪郭の 1 画素以内だけ
do {
    let w = 300, h = 300
    var a = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w {
        let d = (Double(x - 150) * Double(x - 150) + Double(y - 140) * Double(y - 140)).squareRoot()
        a[y * w + x] = d < 100 ? 255 : d < 101.5 ? UInt8(max(0, min(255, (101.5 - d) * 170))) : 0      // 縁だけなだらかに薄くなる
    } }
    let m = HitMask(alpha: a, width: w, height: h)
    var lost = 0, gained = 0, farMismatch = 0
    for y in 0..<h { for x in 0..<w {
        let o = opaqueOld(a, w, h, x, y), n = m.hit(x: x, y: y)
        if o && !n { lost += 1 }
        if !o && n { gained += 1 }
        if o != n {
            var near = false     // 3×3 の中に古い判定で反対の点がある＝輪郭の 1 画素以内
            for dy in -1...1 { for dx in -1...1 { if opaqueOld(a, w, h, x + dx, y + dy) != o { near = true } } }
            if !near { farMismatch += 1 }
        }
    } }
    check(lost == 0, "古い判定で当たりだった点は、新しい判定でも全部当たり（取りこぼし \(lost)）")
    check(farMismatch == 0, "輪郭の 1 画素より遠くで違う点は無い（\(farMismatch)）")
    check(Double(gained) / Double(w * h) < 0.01, "広がった点は全体の 1% 未満（\(gained) / \(w * h)）")
    // 輪郭に近い点（外へ 1.5 画素以内）以外では完全に一致
    var farFromEdge = 0
    for y in 0..<h { for x in 0..<w {
        let d = (Double(x - 150) * Double(x - 150) + Double(y - 140) * Double(y - 140)).squareRoot()
        if abs(d - 101) > 2.5 && opaqueOld(a, w, h, x, y) != m.hit(x: x, y: y) { farFromEdge += 1 }
    } }
    check(farFromEdge == 0, "輪郭から 2.5 画素より遠い所はすべて一致（\(farFromEdge)）")
}
// 大きさ：16 コマ・11 行の絵（4432×3300）
do {
    let w = 277 * 16, h = 300 * 11
    let m = HitMask(alpha: [UInt8](repeating: 0, count: w * h), width: w, height: h)
    print("INFO 4432×3300 の判定用 \(w * h / 1024) KB → \(m.byteCount / 1024) KB")
    check(m.byteCount * 30 < w * h && m.byteCount < 500_000, "判定用の大きさ 14.6MB → 0.5MB 未満")
}

// ---- 案 2 止まっている間は描かない ----
// コマの長さのゆらぎ（SKAction の wait(forDuration:withRange:) と同じ ±17.5%）
check(abs(IdlePure.jittered(1, unit: 0.5) - 1) < 1e-12 && abs(IdlePure.jittered(1, unit: 0) - 0.825) < 1e-12 && abs(IdlePure.jittered(1, unit: 1) - 1.175) < 1e-12, "ゆらぎは ±17.5%")
check(IdlePure.jittered(1, unit: -3) == IdlePure.jittered(1, unit: 0) && IdlePure.jittered(1, unit: 9) == IdlePure.jittered(1, unit: 1), "乱数が範囲外でも丸める")
// コマ送り
let durs = [0.28, 0.11, 0.11, 0.14, 0.14, 0.32]
let half = { 0.5 }
var a0 = IdlePure.advance(index: 0, next: 10, now: 9.99, durs: durs, rnd: half)
check(!a0.advanced && a0.index == 0 && a0.next == 10, "まだ時刻でなければ進めない")
a0 = IdlePure.advance(index: 0, next: 10, now: 10.0, durs: durs, rnd: half)
check(a0.advanced && a0.index == 1 && abs(a0.next - 10.11) < 1e-9, "時刻ちょうどで 1 コマ進む（次は +0.11）")
a0 = IdlePure.advance(index: 0, next: 10, now: 10.2, durs: durs, rnd: half)
check(a0.index == 2 && abs(a0.next - 10.22) < 1e-9, "遅れても数コマ分を一度に追いつく（0.11+0.11 → コマ 2）")
a0 = IdlePure.advance(index: 5, next: 10, now: 10.0, durs: durs, rnd: half)
check(a0.index == 0, "最後のコマの次は最初に戻る")
a0 = IdlePure.advance(index: 0, next: 10, now: 500, durs: durs, rnd: half)
check(a0.advanced && a0.next > 500 && a0.next <= 500.4, "ものすごく遅れたら追いつかず、いまから数え直す（\(a0.next)）")
check(!IdlePure.advance(index: 0, next: 0, now: 1, durs: [], rnd: half).advanced, "コマが無くても落ちない")
// 呼吸の段（キャラの高さ 300 画素・振れ幅 0.007 → ±2.1 画素 → 段は -2…2）
let amp = 0.007, per = 3.4, hpx = 300.0
check(IdlePure.breathLevel(t: 0, amp: amp, period: per, heightPx: hpx) == 0, "呼吸 t=0 は段 0")
check(IdlePure.breathLevel(t: per / 4, amp: amp, period: per, heightPx: hpx) == 2 && IdlePure.breathLevel(t: per * 3 / 4, amp: amp, period: per, heightPx: hpx) == -2, "いちばん伸びたとき +2、縮んだとき -2")
check(IdlePure.breathLevel(t: 1, amp: 0, period: per, heightPx: hpx) == 0 && IdlePure.breathLevel(t: 1, amp: amp, period: per, heightPx: 0) == 0 && IdlePure.breathLevel(t: 1, amp: amp, period: 0, heightPx: hpx) == 0, "振れ幅 0・高さ 0・周期 0 は段 0")
var lo = 0, hi = 0
for i in 0..<3400 { let l = IdlePure.breathLevel(t: Double(i) / 1000, amp: amp, period: per, heightPx: hpx); lo = min(lo, l); hi = max(hi, l) }
check(lo == -2 && hi == 2, "段は -2〜2 のあいだ（\(lo)〜\(hi)）")
// 次に段が変わる時刻
let n0 = IdlePure.breathNextChange(after: 0, amp: amp, period: per, heightPx: hpx)
check(n0 != nil && n0! > 0.12 && n0! < 0.14, "t=0 のあと最初に段が変わるのは 0.13 秒ごろ（\(n0 ?? -1)）")
var okNoChange = true, changes = 0, tcur = 100.0
let endT = tcur + per
while tcur < endT {
    guard let nx = IdlePure.breathNextChange(after: tcur, amp: amp, period: per, heightPx: hpx) else { okNoChange = false; break }
    let before = IdlePure.breathLevel(t: tcur, amp: amp, period: per, heightPx: hpx)
    var s = tcur + 0.001
    while s < nx - 0.0051 { if IdlePure.breathLevel(t: s, amp: amp, period: per, heightPx: hpx) != before { okNoChange = false }; s += 0.001 }
    if IdlePure.breathLevel(t: nx, amp: amp, period: per, heightPx: hpx) == before { okNoChange = false }
    changes += 1; tcur = nx
}
check(okNoChange, "次の変わり目まで段は変わらず、変わり目では必ず変わる")
check(changes >= 7 && changes <= 9, "呼吸の 1 周（3.4 秒）で段が変わるのは 8 回ほど（\(changes)）")
check(IdlePure.breathNextChange(after: 0, amp: 0, period: per, heightPx: hpx) == nil, "振れ幅 0 なら変わらない")
check(IdlePure.breathNextChange(after: 0, amp: 0.0005, period: per, heightPx: 100) == nil, "振れ幅が 0.5 画素未満なら変わらない（nil）")
// 次に描く時刻
check(IdlePure.nextDraw(now: 5, calmNext: 5.3, breathNext: 5.1, lastDraw: 5) == 5.1, "コマと呼吸の早い方")
check(IdlePure.nextDraw(now: 5, calmNext: 5.3, breathNext: nil, lastDraw: 5) == 5.3, "呼吸が無ければコマの時刻")
check(IdlePure.nextDraw(now: 5, calmNext: nil, breathNext: nil, lastDraw: 5) == 6, "どちらも無くても 1 秒後には描く（取りこぼしの保険）")
check(IdlePure.nextDraw(now: 5, calmNext: 9, breathNext: 8, lastDraw: 5) == 6, "遠い先の予定でも 1 秒を超えて待たない")
check(IdlePure.nextDraw(now: 5, calmNext: 4.9, breathNext: nil, lastDraw: 4.95) == 5, "過ぎた時刻は「いま」")
// 止めない理由
let flags: [WritableKeyPath<IdlePure.Busy, Bool>] = [\.tweens, \.dragging, \.pressed, \.hooks, \.overlay, \.bubble, \.sleeping, \.actions, \.fading, \.easing, \.pointer]
check(flags.count == 11 && IdlePure.mayPause(enabled: true, busy: IdlePure.Busy()), "何も無ければ止めてよい")
check(!IdlePure.mayPause(enabled: false, busy: IdlePure.Busy()), "設定がオフなら止めない（今まで通り毎回描く）")
for (i, f) in flags.enumerated() { var b = IdlePure.Busy(); b[keyPath: f] = true; check(!IdlePure.mayPause(enabled: true, busy: b) && b.any, "理由 #\(i) が 1 つでもあれば止めない") }

// 描画の立て直し（止めていないのに描かれない＝SpriteKit が戻らない固まり）
let noWake = -Double.infinity
check(IdlePure.stallLimit == 1.0 && IdlePure.kickGap == 2.0, "立て直し：1 秒描かれなければ・2 秒に 1 回まで")
check(IdlePure.needsKick(paused: false, now: 10, lastDraw: 8.9, lastWake: noWake, lastKick: -.infinity), "止めていないのに 1.1 秒描かれていなければ立て直す")
check(!IdlePure.needsKick(paused: false, now: 10, lastDraw: 9.0, lastWake: noWake, lastKick: -.infinity), "ちょうど 1 秒なら、まだ立て直さない")
check(!IdlePure.needsKick(paused: false, now: 10, lastDraw: 9.5, lastWake: noWake, lastKick: -.infinity), "描かれていれば立て直さない")
check(!IdlePure.needsKick(paused: true, now: 10, lastDraw: 0, lastWake: noWake, lastKick: -.infinity), "本当に止めている間は立て直さない（電池のため）")
check(!IdlePure.needsKick(paused: false, now: 10, lastDraw: 0, lastWake: noWake, lastKick: 8.5), "前の立て直しから 2 秒たっていなければ、もう一度はしない")
check(IdlePure.needsKick(paused: false, now: 10, lastDraw: 0, lastWake: noWake, lastKick: 7.9), "2 秒たてば、もう一度立て直す")
check(!IdlePure.needsKick(paused: false, now: 10, lastDraw: 8.95, lastWake: 9.98, lastKick: -.infinity), "止めていたのを起こした直後は、止めていた間（ハートビートの 1 秒）を数えない")
check(IdlePure.needsKick(paused: false, now: 10, lastDraw: 8.0, lastWake: 8.9, lastKick: -.infinity), "起こしてからも 1 秒より長く描かれなければ立て直す")
// 描画回数の見積もり：表示の更新 20 回/秒のもとで、待機のコマ送り＋呼吸の段だけ描く（実際の描画ではなく、時刻の計算の確認）
func simulate(_ durs: [Double], seconds: Double, fps: Double = 20) -> Double {
    var idx = 0, next = IdlePure.jittered(durs[0], unit: 0.37), wakeAt = 0.0, draws = 0, tick = 0.0
    var seed: UInt64 = 12345
    func r() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
    while tick < seconds {
        if tick >= wakeAt {
            draws += 1
            let adv = IdlePure.advance(index: idx, next: next, now: tick, durs: durs, rnd: r); idx = adv.index; next = adv.next
            let nb = IdlePure.breathNextChange(after: tick, amp: amp, period: per, heightPx: hpx)
            wakeAt = IdlePure.nextDraw(now: tick, calmNext: next, breathNext: nb, lastDraw: tick)
        }
        tick += 1 / fps
    }
    return Double(draws) / seconds
}
let idle8 = [0.28, 0.11, 0.11, 0.14, 0.14, 0.32]      // Motion.idle.frames と同じ（main.swift の中なのでここへ写した）
let idle16 = idle8.flatMap { [$0 / 2, $0 / 2] }
let r8 = simulate(idle8, seconds: 120), r16 = simulate(idle16, seconds: 120), r1 = simulate([10.0], seconds: 120)
print("INFO 待機の描画（見積もり・1 秒あたり）8 コマ \(String(format: "%.1f", r8))、16 コマ \(String(format: "%.1f", r16))、コマ送り無し（呼吸だけ）\(String(format: "%.1f", r1))、今まで 20")
check(r8 > 4 && r8 < 9, "8 コマの待機：1 秒 4〜9 回（今まで 20）")
check(r16 > 9 && r16 < 15, "16 コマの待機：1 秒 9〜15 回（今まで 20）")
check(r1 > 1.5 && r1 < 3.2, "呼吸の段だけなら 1 秒 2〜3 回")

// ---- Section 1: 省電力タイマー・アダプティブ監視 ----
// Perch アダプティブ監視間隔
check(abs(PerchGeo.idlePollInterval - 0.2) < 1e-9 && abs(PerchGeo.activePollInterval - 1.0 / 30) < 1e-9 && abs(PerchGeo.activeHoldSeconds - 1.0) < 1e-9, "Perch 定数（静止 0.2s・移動直後 1/30s・保持 1.0s）")
check(PerchGeo.pollInterval(now: 10.0, lastMove: -.infinity) == PerchGeo.idlePollInterval, "一度も動いていなければ低頻度（0.2s）")
check(PerchGeo.pollInterval(now: 10.0, lastMove: 10.0) == PerchGeo.activePollInterval, "動いた瞬間は高頻度（1/30s）")
check(PerchGeo.pollInterval(now: 10.5, lastMove: 10.0) == PerchGeo.activePollInterval, "動いて 0.5 秒後は高頻度（1/30s）")
check(PerchGeo.pollInterval(now: 10.99, lastMove: 10.0) == PerchGeo.activePollInterval, "動いて 0.99 秒後は高頻度（1/30s）")
check(PerchGeo.pollInterval(now: 11.0, lastMove: 10.0) == PerchGeo.idlePollInterval, "動いてちょうど 1.0 秒で低頻度（0.2s）に戻る")
check(PerchGeo.pollInterval(now: 15.0, lastMove: 10.0) == PerchGeo.idlePollInterval, "動いて 5 秒後は低頻度（0.2s）")
check(PerchGeo.pollInterval(now: 9.0, lastMove: 10.0) == PerchGeo.idlePollInterval, "時刻が逆転しても安全に低頻度")

// backupTimer 間隔
check(IdlePure.backupFastInterval == 0.1 && IdlePure.backupSlowInterval == 0.5, "backupTimer 定数 0.1s / 0.5s")
check(IdlePure.backupInterval(paused: true, concealed: false, hasTweens: false, hasHooks: false, pressed: false, kickPending: false) == 0.5, "paused 中かつ何も動いていなければ 0.5s")
check(IdlePure.backupInterval(paused: false, concealed: true, hasTweens: false, hasHooks: false, pressed: false, kickPending: false) == 0.5, "concealed 中かつ何も動いていなければ 0.5s")
check(IdlePure.backupInterval(paused: false, concealed: false, hasTweens: false, hasHooks: false, pressed: false, kickPending: false) == 0.1, "描画中（通常表示）は 0.1s")
check(IdlePure.backupInterval(paused: true, concealed: false, hasTweens: true, hasHooks: false, pressed: false, kickPending: false) == 0.1, "tween 中は 0.1s")
check(IdlePure.backupInterval(paused: true, concealed: false, hasTweens: false, hasHooks: true, pressed: false, kickPending: false) == 0.1, "hook 中は 0.1s")
check(IdlePure.backupInterval(paused: true, concealed: false, hasTweens: false, hasHooks: false, pressed: true, kickPending: false) == 0.1, "押下中は 0.1s")
check(IdlePure.backupInterval(paused: true, concealed: true, hasTweens: false, hasHooks: false, pressed: false, kickPending: true) == 0.1, "kickPending 中は 0.1s")

// AwayWatch タイマー間隔
check(AwayPure.pollInterval(asleep: false) == 10 && AwayPure.pollInterval(asleep: true) == 1, "AwayWatch 起床中は 10s、睡眠中は 1s")

// MeltypeLink ポーリング間隔
let mlNow = Date(timeIntervalSince1970: 1_000_000)
check(MeltypeLinkLogic.pollInterval(enabled: false, running: false, away: false, lastSeen: nil, override: false) == MeltypeLinkLogic.fallbackPollSeconds, "MeltypeLink オフ時は低頻度ポーリング")
check(MeltypeLinkLogic.pollInterval(enabled: true, running: true, away: false, lastSeen: mlNow, override: false) == MeltypeLinkLogic.fallbackPollSeconds, "Meltype 起動中は低頻度ポーリング（通知で即応）")
check(MeltypeLinkLogic.pollInterval(enabled: true, running: false, away: false, lastSeen: mlNow, override: false) == MeltypeLinkLogic.tickSeconds, "猶予カウントダウン中は 3s ポーリング")
check(MeltypeLinkLogic.pollInterval(enabled: true, running: false, away: true, lastSeen: mlNow, override: false) == MeltypeLinkLogic.fallbackPollSeconds, "隠れている間は低頻度ポーリング（通知で即応）")
check(MeltypeLinkLogic.pollInterval(enabled: true, running: false, away: false, lastSeen: mlNow, override: true) == MeltypeLinkLogic.fallbackPollSeconds, "手動呼び戻し中は低頻度ポーリング")

print(failed == 0 ? "OK test_perf \(total) 件" : "NG test_perf \(failed)/\(total) 件失敗")
exit(failed == 0 ? 0 : 1)
