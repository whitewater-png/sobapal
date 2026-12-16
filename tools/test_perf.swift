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

print(failed == 0 ? "OK test_perf \(total) 件" : "NG test_perf \(failed)/\(total) 件失敗")
exit(failed == 0 ? 0 : 1)
