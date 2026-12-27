// Updater.swift の単体・E2E テスト（ネットワークには一切接続せず、モックと実ファイルで検証する）
import Foundation

var ok = 0, ng = 0
func check(_ name: String, _ cond: Bool, _ detail: String = "") {
    if cond { ok += 1 } else { ng += 1; print("NG \(name) \(detail)") }
}

// MARK: 1. バージョン比較
check("normalizeVersion が v/V と空白を外す", UpdaterLogic.normalizeVersion("  v1.2.3 \n") == "1.2.3" && UpdaterLogic.normalizeVersion("V2.0.0") == "2.0.0")
check("isNewer: 1.2.1 > 1.2.0", UpdaterLogic.isNewer(remote: "1.2.1", than: "1.2.0"))
check("isNewer: v1.2.10 > 1.2.2（数値順）", UpdaterLogic.isNewer(remote: "v1.2.10", than: "1.2.2"))
check("isNewer: 2.0.0 > 1.9.9", UpdaterLogic.isNewer(remote: "2.0.0", than: "1.9.9"))
check("isNewer: 1.2.0 == v1.2.0（新しくない）", !UpdaterLogic.isNewer(remote: "v1.2.0", than: "1.2.0"))
check("isNewer: 1.1.9 < 1.2.0（新しくない）", !UpdaterLogic.isNewer(remote: "1.1.9", than: "1.2.0"))
check("isNewer: 正式版 1.2.1 > プレリリース 1.2.1-beta.1", UpdaterLogic.isNewer(remote: "1.2.1", than: "1.2.1-beta.1"))
check("isNewer: プレリリース 1.2.1-beta.1 > 1.2.0", UpdaterLogic.isNewer(remote: "1.2.1-beta.1", than: "1.2.0"))
check("parseVersion: 不正文字列は nil", UpdaterLogic.parseVersion("abc") == nil && UpdaterLogic.parseVersion("") == nil && UpdaterLogic.parseVersion("1.2.x") == nil)

// MARK: 2. URL・ホスト検証
check("latestReleaseURL 正常", UpdaterLogic.latestReleaseURL()?.absoluteString == "https://api.github.com/repos/whitewater-png/sobapal/releases/latest")
check("latestReleaseURL 不正リポジトリ拒否", UpdaterLogic.latestReleaseURL(repo: "../evil/repo") == nil && UpdaterLogic.latestReleaseURL(repo: "noslash") == nil)
check("許可ホスト: github.com https OK", UpdaterLogic.isAllowedDownloadURL(URL(string: "https://github.com/whitewater-png/sobapal/releases/download/v1.3.0/Sobapal-1.3.0-arm64.zip")!))
check("許可ホスト: objects.githubusercontent.com https OK", UpdaterLogic.isAllowedDownloadURL(URL(string: "https://objects.githubusercontent.com/github-production-release-asset/123")!))
check("許可ホスト: release-assets.githubusercontent.com https OK", UpdaterLogic.isAllowedDownloadURL(URL(string: "https://release-assets.githubusercontent.com/a/b")!))
check("拒否ホスト: http は拒否", !UpdaterLogic.isAllowedDownloadURL(URL(string: "http://github.com/whitewater-png/sobapal")!))
check("拒否ホスト: 外部ドメインは拒否", !UpdaterLogic.isAllowedDownloadURL(URL(string: "https://evil.example.com/Sobapal.zip")!))
check("拒否ホスト: 紛らわしいサブドメインは拒否", !UpdaterLogic.isAllowedDownloadURL(URL(string: "https://github.com.evil.com/Sobapal.zip")!))

// MARK: 3. GitHub Releases API JSON パース
let sampleJSON = """
{
  "tag_name": "v1.3.0",
  "draft": false,
  "prerelease": false,
  "html_url": "https://github.com/whitewater-png/sobapal/releases/tag/v1.3.0",
  "body": "・自動アップデートに対応\\r\\n・細かい修正",
  "assets": [
    {"name": "Sobapal-1.3.0-universal.zip", "size": 5000000, "browser_download_url": "https://github.com/whitewater-png/sobapal/releases/download/v1.3.0/Sobapal-1.3.0-universal.zip"},
    {"name": "Sobapal-1.3.0-arm64.zip", "size": 5200000, "browser_download_url": "https://github.com/whitewater-png/sobapal/releases/download/v1.3.0/Sobapal-1.3.0-arm64.zip"},
    {"name": "SHA256SUMS.txt", "size": 90, "browser_download_url": "https://github.com/whitewater-png/sobapal/releases/download/v1.3.0/SHA256SUMS.txt"}
  ]
}
""".data(using: .utf8)!
let parsed = UpdaterLogic.parseRelease(sampleJSON)
check("parseRelease 正常に読める", parsed != nil)
check("parseRelease arm64 ZIP を優先選択", parsed?.zipName == "Sobapal-1.3.0-arm64.zip")
check("parseRelease SHA256SUMS.txt を検出", parsed?.checksumURL?.lastPathComponent == "SHA256SUMS.txt")
check("parseRelease バージョン正規化", parsed?.version == "1.3.0")
check("parseRelease CRLF を LF に整形", parsed?.body == "・自動アップデートに対応\n・細かい修正")

let draftJSON = String(data: sampleJSON, encoding: .utf8)!.replacingOccurrences(of: "\"draft\": false", with: "\"draft\": true").data(using: .utf8)!
check("parseRelease draft は拒否", UpdaterLogic.parseRelease(draftJSON) == nil)
let preJSON = String(data: sampleJSON, encoding: .utf8)!.replacingOccurrences(of: "\"prerelease\": false", with: "\"prerelease\": true").data(using: .utf8)!
check("parseRelease prerelease は拒否", UpdaterLogic.parseRelease(preJSON) == nil)
let evilJSON = String(data: sampleJSON, encoding: .utf8)!.replacingOccurrences(of: "https://github.com/whitewater-png/sobapal/releases/download", with: "https://evil.example.com/dl").data(using: .utf8)!
check("parseRelease 外部ホストのアセットは拒否", UpdaterLogic.parseRelease(evilJSON) == nil)

// MARK: 4. SHA256SUMS.txt パース
let h64 = String(repeating: "a1b2c3d4", count: 8)
let sumsText = """
# comment
\(h64.uppercased())  Sobapal-1.3.0-arm64.zip
\(String(repeating: "0", count: 64)) *Other.zip
\(String(repeating: "f", count: 64)) ./Relative.zip
"""
check("parseSHA256Sums 標準形式＆小文字化", UpdaterLogic.parseSHA256Sums(sumsText, filename: "Sobapal-1.3.0-arm64.zip") == h64)
check("parseSHA256Sums * 形式", UpdaterLogic.parseSHA256Sums(sumsText, filename: "Other.zip") == String(repeating: "0", count: 64))
check("parseSHA256Sums ./ 形式", UpdaterLogic.parseSHA256Sums(sumsText, filename: "Relative.zip") == String(repeating: "f", count: 64))
check("parseSHA256Sums 存在しないファイルは nil", UpdaterLogic.parseSHA256Sums(sumsText, filename: "Missing.zip") == nil)
check("parseSHA256Sums 桁数不足は nil", UpdaterLogic.parseSHA256Sums("abcd  Sobapal-1.3.0-arm64.zip", filename: "Sobapal-1.3.0-arm64.zip") == nil)

// MARK: 5. 自動チェック条件・差し替え可否
let t0 = Date(timeIntervalSince1970: 2_000_000)
check("shouldAutoCheck オフなら false", !UpdaterLogic.shouldAutoCheck(enabled: false, lastChecked: nil, now: t0))
check("shouldAutoCheck オンかつ未確認なら true", UpdaterLogic.shouldAutoCheck(enabled: true, lastChecked: nil, now: t0))
check("shouldAutoCheck 24時間未満なら false", !UpdaterLogic.shouldAutoCheck(enabled: true, lastChecked: t0.addingTimeInterval(-86399), now: t0))
check("shouldAutoCheck 24時間経過なら true", UpdaterLogic.shouldAutoCheck(enabled: true, lastChecked: t0.addingTimeInterval(-86400), now: t0))
check("canInstallInPlace .app + writable なら true", UpdaterLogic.canInstallInPlace(bundleURL: URL(fileURLWithPath: "/Users/test/Applications/deskpet.app"), writable: true))
check("canInstallInPlace 非 .app は false", !UpdaterLogic.canInstallInPlace(bundleURL: URL(fileURLWithPath: "/tmp/deskpet"), writable: true))
check("canInstallInPlace 書き込み不可は false", !UpdaterLogic.canInstallInPlace(bundleURL: URL(fileURLWithPath: "/Applications/deskpet.app"), writable: false))

// MARK: 6. Updater モック通信フロー
let suiteName = "deskpet.updater.test.\(getpid())"
let testDefaults = UserDefaults(suiteName: suiteName)!
defer { testDefaults.removePersistentDomain(forName: suiteName) }
let up = Updater(app: nil, defaults: testDefaults)
up.currentVersionProvider = { "1.2.0" }
up.nowProvider = { t0 }
up.fetchData = { _, cb in cb(.success(sampleJSON)) }
var foundFlag = false
up.checkNow(userInitiated: false) { foundFlag = $0 }
check("モック確認で新バージョンを検出", foundFlag && up.latestRelease?.version == "1.3.0")
if case .available(let v, _, _) = up.phase { check("モック確認後の phase が available(1.3.0)", v == "1.3.0") } else { check("モック確認後の phase が available(1.3.0)", false, "\(up.phase)") }
check("確認後に lastCheckKey が保存される", up.lastChecked == t0)
check("同じバージョンが notifiedVersionKey に記録される", testDefaults.string(forKey: UpdaterLogic.notifiedVersionKey) == "1.3.0")

// 最新版と同じバージョンなら upToDate
up.currentVersionProvider = { "1.3.0" }
up.checkNow(userInitiated: false) { foundFlag = $0 }
check("同一バージョンなら更新なし＆upToDate", !foundFlag && up.phase == .upToDate && up.latestRelease == nil)

// サイレント失敗はエラー表示せず静かに戻す
up.fetchData = { _, cb in cb(.failure(UpdaterError.httpStatus(404))) }
up.checkNow(userInitiated: false) { foundFlag = $0 }
check("サイレント 404 は idle に戻り邪魔しない", !foundFlag && up.phase == .idle)

// MARK: 7. E2E: ダミー .app の ZIP 化 → SHA-256 検証 → ditto 展開 → 署名・ID 検証 → スワップ実行
let fm = FileManager.default
let tmpRoot = fm.temporaryDirectory.appendingPathComponent("sobapal-updater-e2e-\(getpid())", isDirectory: true)
try? fm.removeItem(at: tmpRoot)
try! fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmpRoot) }

func makeDummyApp(at dir: URL, bundleID: String, version: String, sign: Bool) -> URL {
    let app = dir.appendingPathComponent("deskpet.app", isDirectory: true)
    let macos = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
    try! fm.createDirectory(at: macos, withIntermediateDirectories: true)
    let plist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
      <key>CFBundleIdentifier</key><string>\(bundleID)</string>
      <key>CFBundleExecutable</key><string>deskpet</string>
      <key>CFBundlePackageType</key><string>APPL</string>
      <key>CFBundleShortVersionString</key><string>\(version)</string>
    </dict></plist>
    """
    try! plist.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
    let bin = macos.appendingPathComponent("deskpet")
    try! "#!/bin/sh\necho \(version)\n".write(to: bin, atomically: true, encoding: .utf8)
    try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
    if sign {
        let cs = Process()
        cs.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        cs.arguments = ["--force", "--sign", "-", app.path]
        cs.standardOutput = FileHandle.nullDevice; cs.standardError = FileHandle.nullDevice
        try! cs.run(); cs.waitUntilExit()
    }
    return app
}

func zipApp(_ app: URL, to zip: URL) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", app.path, zip.path]
    try! p.run(); p.waitUntilExit()
    assert(p.terminationStatus == 0)
}

// 7a. 正常バンドルの検証成功
let srcGoodDir = tmpRoot.appendingPathComponent("good_src", isDirectory: true)
let goodApp = makeDummyApp(at: srcGoodDir, bundleID: "jp.ryo.deskpet", version: "1.3.0", sign: true)
let goodZip = tmpRoot.appendingPathComponent("good.zip")
zipApp(goodApp, to: goodZip)
let goodHash = try! Updater.sha256Hex(of: goodZip)
check("SHA-256 は 64 桁 hex", goodHash.count == 64)

let goodZipCopy = tmpRoot.appendingPathComponent("good_copy.zip")
try! fm.copyItem(at: goodZip, to: goodZipCopy)
do {
    let prep = try Updater.verifyAndPrepare(zipURL: goodZipCopy, expectedSHA256: goodHash, verifyCodesign: true)
    check("verifyAndPrepare 正常バンドル成功", fm.fileExists(atPath: prep.appURL.path))
    // 7d. スワップヘルパー E2E（スペース含むパスでも安全に差し替え＆掃除されるか）
    let destParent = tmpRoot.appendingPathComponent("My Apps", isDirectory: true)
    let oldApp = makeDummyApp(at: destParent, bundleID: "jp.ryo.deskpet", version: "1.2.0", sign: false)
    // 0.3 秒で終わるダミープロセスを起動して PID 待ちを検証
    let waiter = Process()
    waiter.executableURL = URL(fileURLWithPath: "/bin/sleep")
    waiter.arguments = ["0.3"]
    try! waiter.run()
    let helper = try Updater.spawnSwapHelper(pid: waiter.processIdentifier, dest: oldApp, newApp: prep.appURL, workDir: prep.workDir, openAfter: false)
    waiter.waitUntilExit()
    helper.waitUntilExit()
    let swappedPlist = (try? String(contentsOf: oldApp.appendingPathComponent("Contents/Info.plist"), encoding: .utf8)) ?? ""
    check("スワップヘルパー終了コード 0", helper.terminationStatus == 0)
    check("差し替え先が新バージョン 1.3.0 に更新された", swappedPlist.contains("<string>1.3.0</string>"))
    check("退避フォルダ .old が掃除された", !fm.fileExists(atPath: oldApp.path + ".old"))
    check("作業フォルダが掃除された", !fm.fileExists(atPath: prep.workDir.path))
} catch {
    check("verifyAndPrepare / swap 例外なし", false, "\(error)")
}

// 7b. SHA-256 不一致は拒否
let badHashZip = tmpRoot.appendingPathComponent("badhash.zip")
try! fm.copyItem(at: goodZip, to: badHashZip)
do {
    _ = try Updater.verifyAndPrepare(zipURL: badHashZip, expectedSHA256: String(repeating: "0", count: 64), verifyCodesign: true)
    check("SHA-256 不一致を拒否", false, "通過してしまった")
} catch UpdaterError.checksumMismatch {
    check("SHA-256 不一致を checksumMismatch で拒否", true)
} catch {
    check("SHA-256 不一致を checksumMismatch で拒否", false, "\(error)")
}

// 7c. 偽装 Bundle ID は拒否
let srcEvilDir = tmpRoot.appendingPathComponent("evil_src", isDirectory: true)
let evilApp = makeDummyApp(at: srcEvilDir, bundleID: "com.evil.fake", version: "9.9.9", sign: true)
let evilZip = tmpRoot.appendingPathComponent("evil.zip")
zipApp(evilApp, to: evilZip)
let evilHash = try! Updater.sha256Hex(of: evilZip)
do {
    _ = try Updater.verifyAndPrepare(zipURL: evilZip, expectedSHA256: evilHash, verifyCodesign: true)
    check("偽装 Bundle ID を拒否", false, "通過してしまった")
} catch UpdaterError.invalidBundle {
    check("偽装 Bundle ID を invalidBundle で拒否", true)
} catch {
    check("偽装 Bundle ID を invalidBundle で拒否", false, "\(error)")
}

print("updater: ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
