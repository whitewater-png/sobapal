// 見張り中も空き容量を見る（案 9）。ファイルを落とした見張りの確認のたびに保存先の空きを調べ、
// 5 GB を切ったら 1 回だけ知らせる（開始時の 10 GB 未満の注意は Drop.swift に今まで通りある）
import Foundation

// PURE-BEGIN
struct FreeSpaceGuard: Equatable {
    static let threshold: Int64 = 5_000_000_000
    static let severe: Int64 = 1_000_000_000
    enum Level: Equatable { case under5, under1 }
    private(set) var warned = false             // 5 GB の知らせを済ませた（見張り 1 件につき 1 回）
    private(set) var severeArmed = false        // 開始時にすでに 5 GB 未満だった見張りだけ、1 GB を切ったときにもう 1 回知らせる

    /// startFree: 開始時の空き。すでに 5 GB 未満なら、開始時の注意が出ているので 5 GB の知らせは続けて言わない。
    /// そのかわり、そこからさらに 1 GB を切ったときは 1 回だけ言う（開始時に 1 GB 未満なら言わない）
    init(startFree: Int64? = nil) {
        if let f = startFree, f < Self.threshold { warned = true; severeArmed = f >= Self.severe }
    }

    /// 見張りの確認のたびに空き（バイト）を入れる。取れなければ nil。知らせるべきときだけレベルを返す
    mutating func feed(free: Int64?) -> Level? {
        guard let f = free else { return nil }
        if severeArmed, f < Self.severe { severeArmed = false; return .under1 }
        if !warned, f < Self.threshold { warned = true; return .under5 }
        return nil
    }
}
// PURE-END

enum DiskGuard {
    /// 保存先（見張っているファイルのある場所）の空き。重要な用途で使える分（macOS が「空き」と言う数字）。取れなければ nil
    static func free(_ url: URL) -> Int64? {
        for u in [url, url.deletingLastPathComponent()] {
            if let v = try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage {
                return v
            }
        }
        return nil
    }
}
