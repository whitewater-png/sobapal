// 見張り中も空き容量を見る（案 9）。ファイルを落とした見張りの確認のたびに保存先の空きを調べ、
// 5 GB を切ったら 1 回だけ知らせる（開始時の 10 GB 未満の注意は Drop.swift に今まで通りある）
import Foundation

// PURE-BEGIN
struct FreeSpaceGuard: Equatable {
    static let threshold: Int64 = 5_000_000_000
    private(set) var warned = false

    /// startFree: 開始時の空き。すでに 5 GB 未満なら、開始時の注意が出ているので続けて言わない
    init(startFree: Int64? = nil) {
        if let f = startFree, f < Self.threshold { warned = true }
    }

    /// 見張りの確認のたびに空き（バイト）を入れる。取れなければ nil。知らせるべきときだけ true（見張り 1 件につき 1 回）
    mutating func feed(free: Int64?) -> Bool {
        guard let f = free, !warned, f < Self.threshold else { return false }
        warned = true
        return true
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
