import Foundation

/// 新しく足すファイルの置き場所（30 案の追加分はここを使う）。
/// 確認用アプリが本物のデータに触れないよう、環境変数で差し替えられる。既存のファイル（actions.json など）は今までの場所のまま。
enum DeskpetPaths {
    /// ~/Library/Application Support/deskpet（環境変数 DESKPET_SUPPORT_DIR があればそこ）
    static var support: URL { dir("DESKPET_SUPPORT_DIR", .applicationSupportDirectory) }
    /// ~/Library/Caches/deskpet（環境変数 DESKPET_CACHE_DIR があればそこ）。消えても困らないものだけ置く
    static var cache: URL { dir("DESKPET_CACHE_DIR", .cachesDirectory) }

    private static func dir(_ env: String, _ base: FileManager.SearchPathDirectory) -> URL {
        if let p = ProcessInfo.processInfo.environment[env], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return FileManager.default.urls(for: base, in: .userDomainMask)[0].appendingPathComponent("deskpet", isDirectory: true)
    }
}
