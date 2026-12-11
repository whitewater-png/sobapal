// 台詞：lines.json から読む。中身は文字列だけを受け付け、長さと数を制限する
import Foundation

struct Lines {
    static let maxLength = 80, maxPerKey = 200, maxFileSize = 256_000
    private var table: [String: [String]] = [:]
    private var last = ""

    init(url: URL?) {
        guard let url, let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              size <= Self.maxFileSize, let data = try? Data(contentsOf: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        for (key, value) in obj {
            guard let list = value as? [Any] else { continue }
            let ok = list.compactMap { $0 as? String }.map(Self.clean).filter { !$0.isEmpty }
            table[key] = Array(ok.prefix(Self.maxPerKey))
        }
    }

    /// 制御文字（改行を含む）を除き、長すぎる台詞は切る
    static func clean(_ s: String) -> String {
        let t = s.filter { ch in !ch.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }
        return String(t.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    /// 候補の中から 1 つ。直前と同じ台詞は続けない
    mutating func pick(_ keys: [String]) -> String? {
        let pool = keys.flatMap { table[$0] ?? [] }
        guard var c = pool.randomElement() else { return nil }
        if pool.count > 1 { while c == last { c = pool.randomElement()! } }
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
