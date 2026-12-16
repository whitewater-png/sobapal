// 案 17 よく使うものを右クリックに：アプリ・フォルダ・URL・スクリプトを launcher.json（DeskpetPaths.support）から並べる
import AppKit
import CryptoKit

// PURE-BEGIN 純粋な部分（読み込み・検証・確認の判定）
struct LauncherEntry: Codable, Equatable { var name: String; var kind: String; var target: String }

enum LauncherLogic {
    static let maxCount = 30, nameLimit = 30, pathLimit = 1024, urlLimit = 2000, scriptLimit = 2000
    static let kinds = ["app", "folder", "url", "script"]

    struct Loaded: Equatable {
        var entries: [LauncherEntry] = []
        var invalid = 0          // 読めなかった（飛ばした）件数
        var overflow = 0         // 30 件を超えて表示していない件数（ファイルは書き換えない）
        var unreadable = false   // ファイル全体が配列として読めない
    }

    /// 1 件ずつ読む。壊れた件は飛ばして数え、31 件目からは「超えた」と数える（黙って消さない）
    static func load(_ data: Data?) -> Loaded {
        guard let data else { return Loaded() }
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return Loaded(unreadable: true) }
        var out = Loaded()
        for item in list {
            guard let e = entry(from: item) else { out.invalid += 1; continue }
            if out.entries.count < maxCount { out.entries.append(e) } else { out.overflow += 1 }
        }
        return out
    }

    private static func hasControl(_ s: String, allowLineBreaks: Bool = false) -> Bool {
        s.unicodeScalars.contains { sc in
            if allowLineBreaks && (sc == "\n" || sc == "\t") { return false }
            return CharacterSet.controlCharacters.contains(sc)
        }
    }

    /// 検証して整えた 1 件（だめなら nil）。名前は長すぎたら切らずに断る
    static func entry(from any: Any) -> LauncherEntry? {
        guard let d = any as? [String: Any], let n = d["name"] as? String, let k = d["kind"] as? String,
              let t = d["target"] as? String, kinds.contains(k) else { return nil }
        let name = Lines.clean(n, limit: 10_000)
        guard !name.isEmpty, name.count <= nameLimit else { return nil }
        switch k {
        case "url":
            guard safeURL(t) != nil else { return nil }
            return LauncherEntry(name: name, kind: k, target: t)
        case "script":
            let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty, s.count <= scriptLimit, !hasControl(s, allowLineBreaks: true) else { return nil }
            return LauncherEntry(name: name, kind: k, target: s)
        default:   // app / folder
            let p = t.trimmingCharacters(in: .whitespaces)
            guard !p.isEmpty, p.count <= pathLimit, !hasControl(p), p.hasPrefix("/") || p.hasPrefix("~") else { return nil }
            if k == "app" && (p as NSString).pathExtension.lowercased() != "app" { return nil }   // .app 以外（.command など）は開かない
            return LauncherEntry(name: name, kind: k, target: p)
        }
    }

    /// http/https だけ。file: javascript: 独自のスキーム・ホスト無し・ユーザー名つき・空白や制御文字入りは断る
    static func safeURL(_ s: String) -> URL? {
        guard !s.isEmpty, s.count <= urlLimit, !hasControl(s), s.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let c = URLComponents(string: s), let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty, c.user == nil, c.password == nil else { return nil }
        return c.url
    }

    static func expand(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + String(path.dropFirst(1)) }
        return path
    }

    // 確認済みの印：launcher.json の中身の SHA-256
    static func sha256Hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
    static func needsApproval(hash: String, approved: String?) -> Bool { approved != hash }

    /// 実行前の確認ダイアログの本文。押したスクリプトの名前とコマンド、同じ一覧のほかのスクリプトも見せる
    static func approvalText(picked: LauncherEntry, all: [LauncherEntry]) -> String {
        var s = "「\(picked.name)」を実行します。\n\nコマンド：\n\(String(picked.target.prefix(300)))"
        let others = all.filter { $0.kind == "script" && $0 != picked }
        if !others.isEmpty {
            s += "\n\nこの一覧には、ほかにもスクリプトがあります："
            for o in others.prefix(6) { s += "\n・\(o.name)：\(String(o.target.prefix(60)).replacingOccurrences(of: "\n", with: " "))" }
            if others.count > 6 { s += "\n・ほか \(others.count - 6) 件" }
        }
        s += "\n\n一覧のファイルが書き換わるまで、この確認はもう出ません。"
        return s
    }

    /// メニューに添える注意書き（読めなかった件数など）
    static func notices(_ l: Loaded) -> [String] {
        var out: [String] = []
        if l.unreadable { out.append("launcher.json を読めませんでした（形式を確かめてください）") }
        if l.invalid > 0 { out.append("読めなかった項目が \(l.invalid) 件あります（飛ばしています）") }
        if l.overflow > 0 { out.append("\(maxCount) 件を超えた \(l.overflow) 件は表示していません") }
        return out
    }

    /// 「一覧を編集…」で作る見本（既にファイルがあれば作らない）
    static let sampleJSON = """
    [
      {"name": "計算機", "kind": "app", "target": "/System/Applications/Calculator.app"},
      {"name": "ダウンロード", "kind": "folder", "target": "~/Downloads"},
      {"name": "Apple のページ", "kind": "url", "target": "https://www.apple.com/jp/"},
      {"name": "今日の日付をコピー", "kind": "script", "target": "date +%Y-%m-%d | pbcopy"}
    ]

    """
}
// PURE-END

final class LauncherBox: NSObject {
    weak var app: App?
    /// 確認ダイアログ（確認用アプリでは差し替えて、画面を止めない）
    var confirmScript: (String) -> Bool = { text in
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "スクリプトを実行しますか？"
        a.informativeText = text
        a.addButton(withTitle: "実行する"); a.addButton(withTitle: "やめる")
        return a.runModal() == .alertFirstButtonReturn
    }
    static let approvedKey = "launcherApprovedHash"
    private var snapshot = LauncherLogic.Loaded()
    private var snapshotHash = ""
    private var running: [Process] = []

    init(app: App) { self.app = app; super.init() }

    static var fileURL: URL { DeskpetPaths.support.appendingPathComponent("launcher.json") }

    /// 毎回読み直す（外から書き換えられても追従）。読んだ中身から作ったハッシュと一覧を、同じ瞬間のものとして持つ
    @discardableResult
    func reload() -> LauncherLogic.Loaded {
        let data = try? Data(contentsOf: Self.fileURL)
        snapshot = LauncherLogic.load(data)
        snapshotHash = LauncherLogic.sha256Hex(data ?? Data())
        return snapshot
    }
    var entries: [LauncherEntry] { snapshot.entries }

    // MARK: メニュー
    func fillMenu(_ menu: NSMenu) {
        reload()
        let sub = NSMenu()
        for (i, e) in snapshot.entries.enumerated() {
            let it = NSMenuItem(title: e.name, action: #selector(pick(_:)), keyEquivalent: "")
            it.target = self; it.tag = i
            let symbol = ["app": "app", "folder": "folder", "url": "link", "script": "terminal"][e.kind] ?? "circle"
            it.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            sub.addItem(it)
        }
        if snapshot.entries.isEmpty { let it = sub.addItem(withTitle: "（まだ何もありません）", action: nil, keyEquivalent: ""); it.isEnabled = false }
        for n in LauncherLogic.notices(snapshot) { sub.addItem(withTitle: n, action: nil, keyEquivalent: "").isEnabled = false }
        sub.addItem(.separator())
        let edit = sub.addItem(withTitle: "一覧を編集…", action: #selector(editList), keyEquivalent: ""); edit.target = self
        menu.addItem(withTitle: "よく使うもの", action: nil, keyEquivalent: "").submenu = sub
    }

    @objc private func pick(_ sender: NSMenuItem) { open(index: sender.tag) }

    // MARK: 開く
    /// 開けたら true。種類ごとの確かめは、開く直前にもう一度行う
    @discardableResult
    func open(index: Int) -> Bool {
        guard snapshot.entries.indices.contains(index) else { return false }
        let e = snapshot.entries[index]
        switch e.kind {
        case "url":
            guard let u = LauncherLogic.safeURL(e.target) else { return fail(e) }
            return NSWorkspace.shared.open(u) || fail(e)
        case "app":
            let u = URL(fileURLWithPath: LauncherLogic.expand(e.target, home: NSHomeDirectory()))
            var dir: ObjCBool = false
            guard u.pathExtension.lowercased() == "app", FileManager.default.fileExists(atPath: u.path, isDirectory: &dir), dir.boolValue else { return fail(e) }
            NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, err in
                if err != nil { DispatchQueue.main.async { _ = self?.fail(e) } }
            }
            return true
        case "folder":
            let u = URL(fileURLWithPath: LauncherLogic.expand(e.target, home: NSHomeDirectory()), isDirectory: true)
            var dir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir), dir.boolValue else { return fail(e) }
            return NSWorkspace.shared.open(u) || fail(e)
        case "script": return runScript(e)
        default: return fail(e)
        }
    }

    private func fail(_ e: LauncherEntry) -> Bool {
        app?.speak((app?.line("launcher_fail", "開けませんでした。見つからないか、開けない場所です：") ?? "") + e.name)
        return false
    }

    /// スクリプト：/bin/zsh -c（ログインシェルにしない）。一覧のファイルの中身が前に確認したものと違うときだけ、実行前に確認する
    private func runScript(_ e: LauncherEntry) -> Bool {
        let approved = app?.defaults.string(forKey: Self.approvedKey)
        if LauncherLogic.needsApproval(hash: snapshotHash, approved: approved) {
            guard confirmScript(LauncherLogic.approvalText(picked: e, all: snapshot.entries)) else { return false }
            app?.defaults.set(snapshotHash, forKey: Self.approvedKey)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", e.target]
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin") + ":/opt/homebrew/bin:/usr/local/bin"
        p.environment = env
        p.terminationHandler = { [weak self] done in DispatchQueue.main.async { self?.running.removeAll { $0 === done } } }
        do { try p.run() } catch { return fail(e) }
        running.append(p)
        if let app, !app.quiet.holding { app.bubble.say("「\(e.name)」を実行しました。", near: app.petFrame, hold: 3) }
        return true
    }

    // MARK: 一覧を編集
    /// 無ければ見本を作る（あれば何も書き換えない）。Finder で表示する
    @objc func editList() {
        ensureSample()
        NSWorkspace.shared.activateFileViewerSelecting([Self.fileURL])
    }

    /// ファイルが無いときだけ見本を作る（既にあれば何も書き換えない）。作ったら true
    @discardableResult
    func ensureSample() -> Bool {
        let url = Self.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard !FileManager.default.fileExists(atPath: url.path) else { return false }
        return (try? Data(LauncherLogic.sampleJSON.utf8).write(to: url, options: [.withoutOverwriting])) != nil
    }
}
