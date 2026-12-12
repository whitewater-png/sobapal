// 台詞：lines.json から読む。中身は文字列だけを受け付け、長さと数を制限する
import Foundation

struct Lines {
    static let maxLength = 60, maxPerKey = 200, maxFileSize = 256_000
    private var table: [String: [String]] = [:]
    private var last = ""

    init(url: URL?) {
        guard let url, let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              size <= Self.maxFileSize, let data = try? Data(contentsOf: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        for (key, value) in obj {
            guard let list = value as? [Any] else { continue }
            var seen = Set<String>()                    // 同じ台詞は 1 つにまとめる
            let ok = list.compactMap { $0 as? String }.map { Self.clean($0) }.filter { !$0.isEmpty && seen.insert($0).inserted }
            table[key] = Array(ok.prefix(Self.maxPerKey))
        }
    }

    /// 制御文字（改行・文字の向きを変える記号・ゼロ幅文字を含む）を除き、長すぎる台詞は切る
    static func clean(_ s: String, limit: Int = maxLength) -> String {
        // controlCharacters は Cc と Cf（書式文字）の両方を含む。絵文字をつなぐ ZWJ（U+200D）だけは残す
        let t = s.filter { ch in
            ch.unicodeScalars.count <= 8 &&               // 結合文字を大量に重ねた 1 文字は捨てる
            !ch.unicodeScalars.contains { $0.value != 0x200D && CharacterSet.controlCharacters.contains($0) }
        }
        return String(t.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    /// 候補の中から 1 つ。直前と同じ台詞は続けない
    mutating func pick(_ keys: [String]) -> String? {
        let pool = keys.flatMap { table[$0] ?? [] }
        let fresh = pool.filter { $0 != last }           // 候補が同じ台詞だけでも止まらない（ループしない）
        guard let c = (fresh.isEmpty ? pool : fresh).randomElement() else { return nil }
        last = c
        return c
    }

    var count: Int { table.values.reduce(0) { $0 + $1.count } }

    static func partOfDay(_ d: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: d) {
        case 5..<11: return "morning"
        case 11..<17: return "day"
        case 17..<22: return "evening"
        default: return "night"
        }
    }
}
