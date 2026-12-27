// 自動アップデート確認と安全な差し替え（GitHub Releases）
// ネットに送るのは api.github.com / github.com の公開リリース情報取得と配布 ZIP・SHA256SUMS.txt の取得だけ（HTTPS・クッキー不使用・個人情報なし）
import AppKit
import CryptoKit
import Foundation

// PURE-BEGIN 純粋な部分（バージョン比較・JSON/SHA256 パース・URL 検証・差し替えスクリプト生成）
struct UpdateRelease: Equatable {
    let tagName: String
    let version: String
    let htmlURL: URL
    let body: String
    let zipName: String
    let zipURL: URL
    let zipSize: Int64
    let checksumURL: URL?
}

struct UpdaterSnapshot: Equatable {
    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, notes: String, url: URL)
        case downloading(version: String, progress: Double)
        case installing(version: String)
        case error(String)
    }
    let currentVersion: String
    let phase: Phase
    let lastChecked: Date?
    let canInstallInPlace: Bool
}

enum UpdaterLogic {
    static let repo = "whitewater-png/sobapal"
    static let settingKey = "autoUpdate"
    static let lastCheckKey = "updaterLastCheck"
    static let notifiedVersionKey = "updaterNotifiedVersion"
    static let checkInterval: TimeInterval = 24 * 3600           // 自動確認の間隔（24 時間）
    static let pollInterval: TimeInterval = 6 * 3600             // 起動したままの日またぎ確認タイマー（6 時間おきに 24 時間経過を判定）
    static let launchDelay: TimeInterval = 30                    // 起動直後の負荷を避けて 30 秒後に確認
    static let requestTimeout: TimeInterval = 15
    static let downloadTimeout: TimeInterval = 120
    static let maxMetaBytes = 512_000                            // Releases API / SHA256SUMS.txt の上限（512 KB）
    static let maxZipBytes: Int64 = 200_000_000                  // 配布 ZIP の上限（200 MB）
    static let expectedBundleID = "jp.ryo.deskpet"

    static let allowedHosts: Set<String> = [
        "api.github.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
        "codeload.github.com",
    ]

    static var releasesPageURL: URL {
        URL(string: "https://github.com/\(repo)/releases")!
    }

    /// GitHub Releases latest API の URL
    static func latestReleaseURL(repo: String = UpdaterLogic.repo) -> URL? {
        let parts = repo.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let okChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy { okChars.contains($0) } }) else { return nil }
        var c = URLComponents()
        c.scheme = "https"
        c.host = "api.github.com"
        c.path = "/repos/\(parts[0])/\(parts[1])/releases/latest"
        return c.url
    }

    /// ダウンロード・リダイレクト先として安全な URL か（HTTPS かつ GitHub 公式ホストのみ）
    static func isAllowedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return allowedHosts.contains(host)
    }

    /// タグ名・バージョン文字列の正規化（先頭の v/V と前後空白を除去）
    static func normalizeVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        return s
    }

    /// SemVer 形式の分解（major.minor.patch[-prerelease][+build]）
    static func parseVersion(_ raw: String) -> (nums: [Int], prerelease: String?)? {
        let s = normalizeVersion(raw)
        guard !s.isEmpty else { return nil }
        let noBuild = s.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? s
        let dashParts = noBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let core = String(dashParts[0])
        let pre = dashParts.count > 1 ? String(dashParts[1]) : nil
        let segs = core.split(separator: ".", omittingEmptySubsequences: false)
        guard !segs.isEmpty, segs.count <= 4 else { return nil }
        var nums: [Int] = []
        for seg in segs {
            guard !seg.isEmpty, seg.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(seg) else { return nil }
            nums.append(n)
        }
        return (nums, pre)
    }

    /// a と b をバージョン比較する（a > b なら .orderedDescending）
    static func compareVersions(_ a: String, _ b: String) -> ComparisonResult? {
        guard let pa = parseVersion(a), let pb = parseVersion(b) else { return nil }
        let count = max(pa.nums.count, pb.nums.count)
        for i in 0..<count {
            let va = i < pa.nums.count ? pa.nums[i] : 0
            let vb = i < pb.nums.count ? pb.nums[i] : 0
            if va != vb { return va < vb ? .orderedAscending : .orderedDescending }
        }
        switch (pa.prerelease, pb.prerelease) {
        case (nil, nil): return .orderedSame
        case (.some, nil): return .orderedAscending        // プレリリースは正式版より古い
        case (nil, .some): return .orderedDescending
        case (.some(let x), .some(let y)):
            if x == y { return .orderedSame }
            return x < y ? .orderedAscending : .orderedDescending
        }
    }

    /// remote が current より新しいか
    static func isNewer(remote: String, than current: String) -> Bool {
        compareVersions(remote, current) == .orderedDescending
    }

    /// GitHub Releases API 応答 JSON をパース（draft・prerelease・サイズ超過・非許可 URL は拒否）
    static func parseRelease(_ data: Data) -> UpdateRelease? {
        guard data.count <= maxMetaBytes,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if (obj["draft"] as? Bool) == true { return nil }
        if (obj["prerelease"] as? Bool) == true { return nil }
        guard let tag = obj["tag_name"] as? String else { return nil }
        let ver = normalizeVersion(tag)
        guard parseVersion(ver) != nil else { return nil }
        guard let htmlStr = obj["html_url"] as? String, let htmlURL = URL(string: htmlStr),
              isAllowedDownloadURL(htmlURL) else { return nil }
        guard let assets = obj["assets"] as? [[String: Any]], !assets.isEmpty else { return nil }

        struct Asset { let name: String; let url: URL; let size: Int64 }
        let parsed: [Asset] = assets.compactMap { a in
            guard let name = a["name"] as? String, !name.isEmpty, !name.contains("/"), !name.contains(".."),
                  let urlStr = a["browser_download_url"] as? String, let url = URL(string: urlStr),
                  isAllowedDownloadURL(url) else { return nil }
            let size = (a["size"] as? NSNumber)?.int64Value ?? 0
            guard size > 0, size <= maxZipBytes else { return nil }
            return Asset(name: name, url: url, size: size)
        }
        // arm64 の .zip を最優先、無ければ他の .zip
        let zips = parsed.filter { $0.name.lowercased().hasSuffix(".zip") }
        let chosen = zips.first(where: { $0.name.lowercased().contains("arm64") })
            ?? zips.first(where: { $0.name.lowercased().contains("sobapal") || $0.name.lowercased().contains("deskpet") })
            ?? zips.first
        guard let zip = chosen else { return nil }

        let checksum = parsed.first(where: { $0.name == "SHA256SUMS.txt" || $0.name.lowercased() == "sha256sums.txt" })?.url
        let rawBody = (obj["body"] as? String) ?? ""
        let cleanBody = cleanReleaseNotes(rawBody)
        return UpdateRelease(tagName: tag, version: ver, htmlURL: htmlURL, body: cleanBody,
                             zipName: zip.name, zipURL: zip.url, zipSize: zip.size, checksumURL: checksum)
    }

    /// リリースノートの整形（制御文字除去・最大 600 文字・空行整理）
    static func cleanReleaseNotes(_ raw: String, limit: Int = 600) -> String {
        let filtered = String(raw.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || $0.value >= 0x20 })
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if filtered.count <= limit { return filtered }
        return String(filtered.prefix(limit)) + "…"
    }

    /// SHA256SUMS.txt から指定ファイル名の 64 桁 16 進数ハッシュを取り出す
    static func parseSHA256Sums(_ text: String, filename: String) -> String? {
        let target = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            // "<64hex>  <filename>" / "<64hex> *<filename>" / "<64hex> <filename>"
            guard let wsIdx = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else { continue }
            let hash = String(line[..<wsIdx]).lowercased()
            guard hash.count == 64, hash.unicodeScalars.allSatisfy({
                (0x30...0x39).contains($0.value) || (0x61...0x66).contains($0.value)
            }) else { continue }
            var name = String(line[wsIdx...]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            if name.hasPrefix("./") { name.removeFirst(2) }
            if name == target { return hash }
        }
        return nil
    }

    /// 自動確認を実行すべきタイミングか
    static func shouldAutoCheck(enabled: Bool, lastChecked: Date?, now: Date) -> Bool {
        guard enabled else { return false }
        guard let lastChecked else { return true }
        return now.timeIntervalSince(lastChecked) >= checkInterval
    }

    /// その場で差し替え可能か（.app バンドルかつ親フォルダへ書き込み可能）
    static func canInstallInPlace(bundleURL: URL, writable: Bool) -> Bool {
        bundleURL.pathExtension.lowercased() == "app" && writable
    }

    /// アプリ終了後に安全に .app を入れ替えて再起動する POSIX sh スクリプト（パスはすべて位置引数 $1〜$4 で渡す）
    static let swapHelperScript = """
    set -u
    PID="$1"
    DEST="$2"
    NEW_APP="$3"
    WORK="$4"
    OPEN_AFTER="${5:-1}"
    i=0
    while [ "$i" -lt 75 ]; do
      kill -0 "$PID" 2>/dev/null || break
      sleep 0.2
      i=$((i + 1))
    done
    if kill -0 "$PID" 2>/dev/null; then
      rm -rf "$WORK"
      exit 1
    fi
    OLD="$DEST.old"
    rm -rf "$OLD"
    if [ -e "$DEST" ]; then
      if ! mv "$DEST" "$OLD"; then
        rm -rf "$WORK"
        exit 1
      fi
    fi
    if mv "$NEW_APP" "$DEST"; then
      rm -rf "$OLD"
      rm -rf "$WORK"
      if [ "$OPEN_AFTER" = "1" ]; then
        open "$DEST"
      fi
      exit 0
    else
      [ -e "$OLD" ] && mv "$OLD" "$DEST"
      rm -rf "$WORK"
      exit 1
    fi
    """
}
// PURE-END

/// リダイレクト先も GitHub 公式ホストに限定し、ダウンロード進捗を伝える URLSession デリゲート
private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, URLSessionTaskDelegate {
    var onProgress: ((Double) -> Void)?
    var onFinish: ((Result<URL, Error>) -> Void)?
    private var lastReportedAt: TimeInterval = 0
    private var lastReportedProgress: Double = -1
    private var completed = false

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, UpdaterLogic.isAllowedDownloadURL(url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > UpdaterLogic.maxZipBytes {
            downloadTask.cancel()
            return
        }
        guard totalBytesExpectedToWrite > 0 else { return }
        let p = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        let now = ProcessInfo.processInfo.systemUptime
        if p - lastReportedProgress >= 0.02 || now - lastReportedAt >= 0.15 || p >= 1.0 {
            lastReportedProgress = p
            lastReportedAt = now
            DispatchQueue.main.async { [weak self] in self?.onProgress?(p) }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            finish(.failure(UpdaterError.httpStatus(http.statusCode)))
            return
        }
        // URLSession が一時ファイルを消す前に安全な一時ファイルへ退避する
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("sobapal-dl-\(UUID().uuidString).zip")
        do {
            try FileManager.default.moveItem(at: location, to: dst)
            finish(.success(dst))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !completed else { return }
        completed = true
        DispatchQueue.main.async { [weak self] in self?.onFinish?(result) }
    }
}

enum UpdaterError: LocalizedError {
    case invalidURL
    case httpStatus(Int)
    case noRelease
    case missingChecksum
    case checksumMismatch
    case extractFailed
    case invalidBundle(String)
    case notWritable(String)
    case helperFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "更新先の URL が正しくありません。"
        case .httpStatus(404): return "リリースが見つかりません（リポジトリが非公開か、まだ公開されていません）。"
        case .httpStatus(403): return "GitHub のアクセス上限に達しました。しばらくしてからもう一度お試しください。"
        case .httpStatus(let code): return "更新情報の取得に失敗しました（HTTP \(code)）。"
        case .noRelease: return "公開リリース情報を読み取れませんでした。"
        case .missingChecksum: return "整合性確認用の SHA256SUMS.txt が見つかりませんでした。安全のため中止します。"
        case .checksumMismatch: return "ダウンロードしたファイルの検証（SHA-256）に一致しませんでした。安全のため中止します。"
        case .extractFailed: return "ダウンロードした ZIP の展開に失敗しました。"
        case .invalidBundle(let detail): return "展開したアプリの検証に失敗しました（\(detail)）。"
        case .notWritable(let path): return "インストール先に書き込めません（\(path)）。リリースページから手動で入れ替えてください。"
        case .helperFailed: return "差し替え処理の起動に失敗しました。"
        }
    }
}

/// API / SHA256SUMS.txt 取得時のリダイレクト先も GitHub 公式ホストに限定するデリゲート
private final class UpdateRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, UpdaterLogic.isAllowedDownloadURL(url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}

/// 自動アップデート確認・ダウンロード・検証・差し替えの実行エンジン
final class Updater {
    static let stateChangedNotification = Notification.Name("DeskpetUpdaterStateChanged")

    weak var app: App?
    let defaults: UserDefaults

    /// 差し替え可能な依存（単体テストでネットワーク・バージョン・バンドルを差し替えられる）
    var currentVersionProvider: () -> String = {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }
    var bundleURLProvider: () -> URL = { Bundle.main.bundleURL }
    var nowProvider: () -> Date = { Date() }
    var fetchData: ((URL, @escaping (Result<Data, Error>) -> Void) -> Void)?

    private(set) var phase: UpdaterSnapshot.Phase = .idle {
        didSet {
            if phase != oldValue {
                NotificationCenter.default.post(name: Self.stateChangedNotification, object: self)
            }
        }
    }
    private(set) var latestRelease: UpdateRelease?
    private var pollTimer: Timer?
    private var activeSession: URLSession?
    private var activeDelegate: UpdateDownloadDelegate?
    private var busy = false

    private static let redirectGuard = UpdateRedirectGuard()
    private static let apiSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = UpdaterLogic.requestTimeout
        c.timeoutIntervalForResource = UpdaterLogic.requestTimeout
        c.httpCookieStorage = nil
        c.urlCache = nil
        return URLSession(configuration: c, delegate: redirectGuard, delegateQueue: nil)
    }()

    init(app: App?, defaults: UserDefaults = .standard) {
        self.app = app
        self.defaults = defaults
    }

    var currentVersion: String { UpdaterLogic.normalizeVersion(currentVersionProvider()) }

    var autoCheckEnabled: Bool {
        defaults.object(forKey: UpdaterLogic.settingKey) as? Bool ?? true
    }

    var lastChecked: Date? {
        let ts = defaults.double(forKey: UpdaterLogic.lastCheckKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    var canInstallInPlace: Bool {
        let url = bundleURLProvider()
        let parent = url.deletingLastPathComponent().path
        let writable = FileManager.default.isWritableFile(atPath: parent)
            && (!FileManager.default.fileExists(atPath: url.path) || FileManager.default.isWritableFile(atPath: url.path))
        return UpdaterLogic.canInstallInPlace(bundleURL: url, writable: writable)
    }

    var snapshot: UpdaterSnapshot {
        UpdaterSnapshot(currentVersion: currentVersion, phase: phase,
                        lastChecked: lastChecked, canInstallInPlace: canInstallInPlace)
    }

    /// 起動時に呼ぶ。自動チェックが有効なら 30 秒後に確認し、その後 6 時間おきに 24 時間経過を見る
    func start() {
        let env = ProcessInfo.processInfo.environment
        if env["DESKPET_TEST_MENU"] == "1" || env["DESKPET_DISABLE_UPDATER"] == "1" { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + UpdaterLogic.launchDelay) { [weak self] in
            self?.checkIfDue()
        }
        pollTimer?.invalidate()
        let t = Timer(timeInterval: UpdaterLogic.pollInterval, repeats: true) { [weak self] _ in
            self?.checkIfDue()
        }
        t.tolerance = 300
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        activeSession?.invalidateAndCancel()
        activeSession = nil
        activeDelegate = nil
    }

    func checkIfDue() {
        guard UpdaterLogic.shouldAutoCheck(enabled: autoCheckEnabled, lastChecked: lastChecked, now: nowProvider()) else { return }
        checkNow(userInitiated: false)
    }

    /// リリースページを既定ブラウザで開く
    func openReleasesPage() {
        let url = latestRelease?.htmlURL ?? UpdaterLogic.releasesPageURL
        NSWorkspace.shared.open(url)
    }

    /// 最新リリースを確認する
    func checkNow(userInitiated: Bool, completion: ((Bool) -> Void)? = nil) {
        guard !busy else { completion?(false); return }
        guard let apiURL = UpdaterLogic.latestReleaseURL() else {
            if userInitiated { phase = .error(UpdaterError.invalidURL.localizedDescription) }
            completion?(false)
            return
        }
        busy = true
        phase = .checking
        let finish: (Bool) -> Void = { [weak self] found in
            self?.busy = false
            completion?(found)
        }
        performFetchData(apiURL) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let err):
                if userInitiated {
                    self.phase = .error(err.localizedDescription)
                    self.showMessageAlert(title: "アップデートを確認できませんでした", message: err.localizedDescription)
                } else {
                    // サイレント確認の失敗はユーザーを邪魔せず静かに戻す
                    self.phase = self.latestRelease.map { .available(version: $0.version, notes: $0.body, url: $0.htmlURL) } ?? .idle
                }
                finish(false)
            case .success(let data):
                self.defaults.set(self.nowProvider().timeIntervalSince1970, forKey: UpdaterLogic.lastCheckKey)
                guard let rel = UpdaterLogic.parseRelease(data) else {
                    if userInitiated {
                        self.phase = .error(UpdaterError.noRelease.localizedDescription)
                        self.showMessageAlert(title: "アップデートを確認できませんでした", message: UpdaterError.noRelease.localizedDescription)
                    } else {
                        self.phase = .idle
                    }
                    finish(false)
                    return
                }
                if UpdaterLogic.isNewer(remote: rel.version, than: self.currentVersion) {
                    self.latestRelease = rel
                    self.phase = .available(version: rel.version, notes: rel.body, url: rel.htmlURL)
                    finish(true)
                    if userInitiated {
                        self.promptAndInstall()
                    } else {
                        self.notifyAvailableOnce(rel)
                    }
                } else {
                    self.latestRelease = nil
                    self.phase = .upToDate
                    finish(false)
                    if userInitiated {
                        self.showMessageAlert(title: "最新の状態です", message: "Sobapal v\(self.currentVersion) は最新バージョンです。")
                    }
                }
            }
        }
    }

    private func notifyAvailableOnce(_ rel: UpdateRelease) {
        let already = defaults.string(forKey: UpdaterLogic.notifiedVersionKey)
        guard already != rel.version else { return }
        defaults.set(rel.version, forKey: UpdaterLogic.notifiedVersionKey)
        app?.speak("新しい Sobapal v\(rel.version) が届いています。メニューや設定からアップデートできます。", hold: 10)
    }

    /// 確認ダイアログを出してからダウンロード・検証・差し替えを行う
    func promptAndInstall() {
        guard let rel = latestRelease else {
            checkNow(userInitiated: true)
            return
        }
        guard !busy else { return }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Sobapal v\(rel.version) にアップデートしますか？"
        let dest = bundleURLProvider()
        let inPlace = canInstallInPlace
        var info = "現在: v\(currentVersion) → 新しい版: v\(rel.version)\n"
        if inPlace {
            info += "入れ替え先: \(dest.path)\n"
            info += "SHA-256 を検証してから入れ替え、自動で再起動します。設定・メモ・キャラは引き継がれます。"
            info += "\n（簡易署名のため、アクセシビリティ許可を使っている場合はシステム設定で一度オフ→オンが必要なことがあります）"
        } else {
            info += "この場所（\(dest.path)）は自動差し替えできないため、リリースページから手動で入れ替えてください。"
        }
        if !rel.body.isEmpty {
            info += "\n\n【更新内容】\n\(rel.body)"
        }
        a.informativeText = info
        if inPlace {
            a.addButton(withTitle: "アップデートして再起動")
            a.addButton(withTitle: "リリースページを開く")
            a.addButton(withTitle: "あとで")
            let res = a.runModal()
            if res == .alertFirstButtonReturn {
                downloadAndInstall(rel)
            } else if res == .alertSecondButtonReturn {
                openReleasesPage()
            }
        } else {
            a.addButton(withTitle: "リリースページを開く")
            a.addButton(withTitle: "閉じる")
            if a.runModal() == .alertFirstButtonReturn {
                openReleasesPage()
            }
        }
    }

    /// ダウンロード → SHA-256 検証 → 展開 → バンドル検証 → 差し替え＆再起動
    func downloadAndInstall(_ rel: UpdateRelease) {
        guard !busy else { return }
        let destURL = bundleURLProvider()
        guard canInstallInPlace else {
            let msg = UpdaterError.notWritable(destURL.path).localizedDescription
            phase = .error(msg)
            showMessageAlert(title: "アップデートできませんでした", message: msg)
            return
        }
        guard let checksumURL = rel.checksumURL else {
            let msg = UpdaterError.missingChecksum.localizedDescription
            phase = .error(msg)
            showMessageAlert(title: "アップデートを中止しました", message: msg)
            return
        }
        busy = true
        phase = .downloading(version: rel.version, progress: 0.0)

        // 1. SHA256SUMS.txt を取得
        performFetchData(checksumURL) { [weak self] sumResult in
            guard let self else { return }
            switch sumResult {
            case .failure(let err):
                self.failInstall(err.localizedDescription)
            case .success(let sumData):
                guard let sumText = String(data: sumData, encoding: .utf8),
                      let expectedHash = UpdaterLogic.parseSHA256Sums(sumText, filename: rel.zipName) else {
                    self.failInstall(UpdaterError.missingChecksum.localizedDescription)
                    return
                }
                // 2. ZIP 本体をダウンロード
                self.downloadZip(rel.zipURL, version: rel.version) { [weak self] dlResult in
                    guard let self else { return }
                    switch dlResult {
                    case .failure(let err):
                        self.failInstall(err.localizedDescription)
                    case .success(let zipURL):
                        self.phase = .installing(version: rel.version)
                        // 3. バックグラウンドスレッドで検証・展開・準備
                        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                            guard let self else { return }
                            do {
                                let prepared = try Self.verifyAndPrepare(zipURL: zipURL, expectedSHA256: expectedHash)
                                DispatchQueue.main.async {
                                    self.launchSwapAndTerminate(dest: destURL, newApp: prepared.appURL, workDir: prepared.workDir)
                                }
                            } catch {
                                try? FileManager.default.removeItem(at: zipURL)
                                DispatchQueue.main.async { self.failInstall(error.localizedDescription) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func failInstall(_ message: String) {
        busy = false
        phase = .error(message)
        showMessageAlert(title: "アップデートに失敗しました", message: message)
    }

    private func showMessageAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.addButton(withTitle: "OK")
        a.runModal()
    }

    private func performFetchData(_ url: URL, completion: @escaping (Result<Data, Error>) -> Void) {
        if let custom = fetchData {
            custom(url, completion)
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: UpdaterLogic.requestTimeout)
        req.httpShouldHandleCookies = false
        req.setValue("Sobapal/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        if url.host?.lowercased() == "api.github.com" {
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        }
        let task = Self.apiSession.dataTask(with: req) { data, resp, err in
            DispatchQueue.main.async {
                if let err { completion(.failure(err)); return }
                guard let http = resp as? HTTPURLResponse else { completion(.failure(UpdaterError.noRelease)); return }
                guard http.statusCode == 200 else { completion(.failure(UpdaterError.httpStatus(http.statusCode))); return }
                guard let data, data.count <= UpdaterLogic.maxMetaBytes else { completion(.failure(UpdaterError.noRelease)); return }
                completion(.success(data))
            }
        }
        task.resume()
    }

    private func downloadZip(_ url: URL, version: String, completion: @escaping (Result<URL, Error>) -> Void) {
        let delegate = UpdateDownloadDelegate()
        delegate.onProgress = { [weak self] p in
            self?.phase = .downloading(version: version, progress: p)
        }
        delegate.onFinish = { [weak self] result in
            self?.activeSession?.finishTasksAndInvalidate()
            self?.activeSession = nil
            self?.activeDelegate = nil
            completion(result)
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = UpdaterLogic.requestTimeout
        cfg.timeoutIntervalForResource = UpdaterLogic.downloadTimeout
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        activeSession = session
        activeDelegate = delegate

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: UpdaterLogic.downloadTimeout)
        req.httpShouldHandleCookies = false
        req.setValue("Sobapal/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        task.resume()
    }

    /// ZIP の SHA-256 計算（ストリーミング）
    static func sha256Hex(of fileURL: URL) throws -> String {
        let fh = try FileHandle(forReadingFrom: fileURL)
        defer { try? fh.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = fh.readData(ofLength: 65_536)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// ZIP を SHA-256 検証 → ditto 展開 → バンドル構造・ID・署名検証して差し替え準備
    static func verifyAndPrepare(zipURL: URL, expectedSHA256: String, verifyCodesign: Bool = true) throws -> (appURL: URL, workDir: URL) {
        let fm = FileManager.default
        let actual = try sha256Hex(of: zipURL)
        guard actual.lowercased() == expectedSHA256.lowercased() else {
            throw UpdaterError.checksumMismatch
        }
        let workDir = fm.temporaryDirectory.appendingPathComponent("sobapal-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        var keepWorkDir = false
        defer {
            try? fm.removeItem(at: zipURL)
            if !keepWorkDir { try? fm.removeItem(at: workDir) }
        }

        // ditto で展開（リソースフォーク・署名・権限を保持）
        let extractDir = workDir.appendingPathComponent("extract", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zipURL.path, extractDir.path]
        ditto.standardOutput = FileHandle.nullDevice
        ditto.standardError = FileHandle.nullDevice
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw UpdaterError.extractFailed }

        // .app バンドルを探索
        let entries = (try? fm.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        let appURL = entries.first(where: { $0.lastPathComponent == "deskpet.app" })
            ?? entries.first(where: { $0.pathExtension.lowercased() == "app" })
        guard let appURL else { throw UpdaterError.invalidBundle("アプリ本体が見つかりません") }

        // Info.plist の Bundle ID・実行ファイル検証
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: plistURL),
              let plist = (try? PropertyListSerialization.propertyList(from: plistData, format: nil)) as? [String: Any],
              let bundleID = plist["CFBundleIdentifier"] as? String,
              bundleID == UpdaterLogic.expectedBundleID else {
            throw UpdaterError.invalidBundle("アプリ識別子が一致しません")
        }
        let execName = (plist["CFBundleExecutable"] as? String) ?? "deskpet"
        let execURL = appURL.appendingPathComponent("Contents/MacOS/\(execName)")
        guard fm.isExecutableFile(atPath: execURL.path) else {
            throw UpdaterError.invalidBundle("実行ファイルが見つかりません")
        }

        // 隔離属性があれば解除（失敗しても続行）
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-dr", "com.apple.quarantine", appURL.path]
        xattr.standardOutput = FileHandle.nullDevice
        xattr.standardError = FileHandle.nullDevice
        try? xattr.run()
        xattr.waitUntilExit()

        // コード署名の整合性検証（アドホック署名でも壊れていなければ通る）
        if verifyCodesign {
            let cs = Process()
            cs.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            cs.arguments = ["--verify", "--deep", "--strict", appURL.path]
            cs.standardOutput = FileHandle.nullDevice
            cs.standardError = FileHandle.nullDevice
            try cs.run()
            cs.waitUntilExit()
            guard cs.terminationStatus == 0 else {
                throw UpdaterError.invalidBundle("署名の検証に失敗しました")
            }
        }

        keepWorkDir = true
        return (appURL, workDir)
    }

    private func launchSwapAndTerminate(dest: URL, newApp: URL, workDir: URL) {
        do {
            try Self.spawnSwapHelper(pid: getpid(), dest: dest, newApp: newApp, workDir: workDir, openAfter: true)
            NSApp.terminate(nil)
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            failInstall(UpdaterError.helperFailed.localizedDescription)
        }
    }

    /// 差し替えヘルパーをデタッチ起動する（テスト時は openAfter: false で再起動なし検証可能）
    @discardableResult
    static func spawnSwapHelper(pid: Int32, dest: URL, newApp: URL, workDir: URL, openAfter: Bool) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", UpdaterLogic.swapHelperScript, "_", String(pid), dest.path, newApp.path, workDir.path, openAfter ? "1" : "0"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        return p
    }
}
