// 縮めた絵の保存（案 4）。Sheet を作るとき、表示の大きさに縮めた絵を DeskpetPaths.cache/sheets/ に PNG で保存し、
// 次の起動からはそれを読む（元の大きな WebP を読んで縮める時間とメモリの山を省く）。
// 少しでも合わなければ捨てて元の絵から作り直す。書き込みに失敗しても何も言わず、今までの方法で続ける。
// 消してよいのは自分のフォルダ（cache/sheets）の中の、決まった名前のファイルだけ。最大 8 個、古いものから。
import Foundation
import ImageIO

// PURE-BEGIN
/// 保存した絵の「作り方の材料」。読み込んだあとの検算に使う
struct SheetMeta: Codable, Equatable {
    var version: Int
    var cols: Int, rows: Int                  // 列の数（8 か 16）と行の数（9 か 11）
    var width: Int, height: Int               // 縮めたあとの絵の全体の大きさ（px）
    var cellW: Int, cellH: Int                // 縮めたあとの 1 コマの大きさ（px）
    var srcPath: String, srcSize: Int64, srcMtimeMs: Int64
}

/// 保存した 1 組の情報：作り方の材料と、PNG ファイルの大きさ・チェックサム（途中で切れた・壊れた PNG を見分けるため）
struct SheetRecord: Codable, Equatable {
    var meta: SheetMeta
    var pngBytes: Int
    var pngSum: String
}

enum SheetCachePure {
    /// 保存の形式の版。縮め方や PNG の扱いを変えたら上げる（古いものは使われず、自分のフォルダから消える）
    static let version = 1
    static let maxFiles = 8

    /// 元のファイルのパス・大きさ・更新日時（ミリ秒）・セルの高さ px・形式の版から作るキー（16 文字の 16 進）。
    /// 起動のたびに同じになる必要があるので、毎回違う値になる Swift の hashValue は使わず、FNV-1a（64 ビット）で作る
    static func key(path: String, size: Int64, mtimeMs: Int64, cellH: Int, version: Int = SheetCachePure.version) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in "\(path)\u{0}\(size)\u{0}\(mtimeMs)\u{0}\(cellH)\u{0}\(version)".utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        let s = String(h, radix: 16)
        return String(repeating: "0", count: 16 - s.count) + s
    }

    /// PNG のチェックサム（16 文字の 16 進）。8 バイトずつ混ぜるので速い（10MB で数 ms）。大きさも混ぜる。
    /// 暗号の強さは要らない（壊れた・途中で切れたファイルを見分けるため。ImageIO は途中で切れた PNG でも「読めた」絵を返すことがある）
    static func checksum(_ d: Data) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        d.withUnsafeBytes { raw in
            let n = raw.count / 8
            for i in 0..<n {
                h = (h ^ raw.loadUnaligned(fromByteOffset: i * 8, as: UInt64.self)) &* 0x100000001b3
                h ^= h >> 32
            }
            for i in (n * 8)..<raw.count { h = (h ^ UInt64(raw[i])) &* 0x100000001b3 }
        }
        h = (h ^ UInt64(d.count)) &* 0x100000001b3
        let s = String(h, radix: 16)
        return String(repeating: "0", count: 16 - s.count) + s
    }

    /// 検算。保存してあった情報が、いま作ろうとしているものと全部合い、PNG の大きさ・チェックサム・絵の実際の大きさも合うときだけ true
    static func matches(_ saved: SheetRecord, expect e: SheetMeta, imageWidth: Int, imageHeight: Int, fileBytes: Int, fileSum: String) -> Bool {
        saved.meta == e
            && e.version == version
            && [8, 16].contains(e.cols) && [9, 11].contains(e.rows)
            && e.width == e.cellW * e.cols && e.height == e.cellH * e.rows
            && imageWidth == e.width && imageHeight == e.height
            && saved.pngBytes == fileBytes && saved.pngSum == fileSum
    }

    /// 自分のファイルの名前か（<16 文字の 16 進>.png / .json / それぞれに .tmp）。消すのはこの名前のものだけ
    static func isCacheName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3, parts[0].count == 16,
              parts[0].allSatisfy({ "0123456789abcdef".contains($0) }), ["png", "json"].contains(parts[1]) else { return false }
        return parts.count == 2 || parts[2] == "tmp"
    }

    /// 古いものから消す。keep 個までは残す。protect（いま作ったもの）は消さない。返すのは消すキー（古い順）
    static func evictions(entries: [(key: String, modified: Double)], keep: Int, protect: String? = nil) -> [String] {
        let sorted = entries.sorted { $0.modified != $1.modified ? $0.modified < $1.modified : $0.key < $1.key }
        let over = sorted.count - max(0, keep)
        guard over > 0 else { return [] }
        return sorted.filter { $0.key != protect }.prefix(over).map { $0.key }
    }
}
// PURE-END

enum SheetCache {
    static var dir: URL { DeskpetPaths.cache.appendingPathComponent("sheets", isDirectory: true) }
    private static let queue = DispatchQueue(label: "deskpet.sheetcache", qos: .utility)
    /// 書き込みが終わるまで待つ（試験用。アプリ本体は待たない）
    static func drain() { queue.sync {} }
    /// 確認用：保存の PNG を復号した回数（検算に落ちたものは復号しないことを試験で見る）
    private(set) static var decodeCount = 0
    /// 残す組の数（既定は SheetCachePure.maxFiles＝8。試験だけ小さくする）
    static var limit = SheetCachePure.maxFiles

    /// 元のファイルの情報（パス・大きさ・更新日時）。読めなければ nil（キャッシュは使わない）
    static func source(of url: URL) -> (path: String, size: Int64, mtimeMs: Int64)? {
        let path = url.standardizedFileURL.path
        guard let a = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (a[.size] as? NSNumber)?.int64Value, let m = a[.modificationDate] as? Date else { return nil }
        return (path, size, Int64((m.timeIntervalSince1970 * 1000).rounded()))
    }

    /// 保存してある縮めた絵を読む。無ければ nil。あっても検算（大きさ・チェックサム・材料）が合わなければ捨てて nil
    static func load(key: String, expect: SheetMeta) -> CGImage? {
        let png = dir.appendingPathComponent(key + ".png"), json = dir.appendingPathComponent(key + ".json")
        guard let data = try? Data(contentsOf: json) else { return nil }       // まだ無い（捨てるものも無い）
        // 復号（大きな確保）の前に、ファイルの大きさ・チェックサム・絵の大きさ（ヘッダーだけで分かる）を全部検算する
        guard let saved = try? JSONDecoder().decode(SheetRecord.self, from: data),
              let bytes = try? Data(contentsOf: png, options: .mappedIfSafe),
              let src = CGImageSourceCreateWithData(bytes as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let pw = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let ph = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              SheetCachePure.matches(saved, expect: expect, imageWidth: pw, imageHeight: ph,
                                     fileBytes: bytes.count, fileSum: SheetCachePure.checksum(bytes)) else {
            discard(key); return nil
        }
        decodeCount += 1
        guard let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              img.width == pw, img.height == ph else { discard(key); return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: json.path)   // 使った順に古くなる
        return img
    }

    /// 縮めた絵を保存する（裏で。起動を待たせない）。失敗しても黙って何もしない
    static func store(_ img: CGImage, key: String, meta: SheetMeta) {
        queue.async {
            let fm = FileManager.default
            let png = dir.appendingPathComponent(key + ".png"), json = dir.appendingPathComponent(key + ".json")
            let tmpPNG = dir.appendingPathComponent(key + ".png.tmp"), tmpJSON = dir.appendingPathComponent(key + ".json.tmp")
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                guard let dest = CGImageDestinationCreateWithURL(tmpPNG as CFURL, "public.png" as CFString, 1, nil) else { return }
                CGImageDestinationAddImage(dest, img, nil)
                guard CGImageDestinationFinalize(dest) else { try? fm.removeItem(at: tmpPNG); return }
                let bytes = try Data(contentsOf: tmpPNG, options: .mappedIfSafe)
                let rec = SheetRecord(meta: meta, pngBytes: bytes.count, pngSum: SheetCachePure.checksum(bytes))
                try? fm.removeItem(at: png); try fm.moveItem(at: tmpPNG, to: png)
                try JSONEncoder().encode(rec).write(to: tmpJSON)
                try? fm.removeItem(at: json); try fm.moveItem(at: tmpJSON, to: json)    // 情報が揃ったときに初めて使える
                trim(protect: key)
            } catch {
                try? fm.removeItem(at: tmpPNG); try? fm.removeItem(at: tmpJSON)
            }
        }
    }

    private static func discard(_ key: String) {
        for ext in ["png", "json", "png.tmp", "json.tmp"] { try? FileManager.default.removeItem(at: dir.appendingPathComponent(key + "." + ext)) }
    }

    /// 自分のフォルダの中だけ：8 個を超えたら古いものから消す。途中のまま残った古い一時ファイル・情報の無い PNG も片づける
    private static func trim(protect: String) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        func modified(_ n: String) -> Double {
            ((try? fm.attributesOfItem(atPath: dir.appendingPathComponent(n).path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        }
        let mine = names.filter(SheetCachePure.isCacheName)
        let now = Date().timeIntervalSince1970
        for n in mine where n.hasSuffix(".tmp") && now - modified(n) > 60 { try? fm.removeItem(at: dir.appendingPathComponent(n)) }
        let jsons = mine.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
        for n in mine where n.hasSuffix(".png") && !jsons.contains(String(n.dropLast(4))) && now - modified(n) > 60 {
            try? fm.removeItem(at: dir.appendingPathComponent(n))
        }
        let entries = jsons.map { (key: $0, modified: modified($0 + ".json")) }
        for k in SheetCachePure.evictions(entries: entries, keep: limit, protect: protect) { discard(k) }
    }
}
