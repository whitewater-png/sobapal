// 案 17 よく使うものを右クリックに：アプリ・フォルダ・URL・スクリプトを launcher.json（DeskpetPaths.support）から並べる
import AppKit
import CryptoKit

// PURE-BEGIN 純粋な部分（読み込み・検証・確認の判定）
struct LauncherEntry: Codable, Equatable { var name: String; var kind: String; var target: String }

enum LauncherLogic {
    static let maxCount = 30, nameLimit = 30, pathLimit = 1024, urlLimit = 2000, scriptLimit = 2000
    static let maxFileSize = 256_000                       // これより大きい launcher.json は読まない（メニューを開くたびに読むため）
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
        guard data.count <= maxFileSize else { return Loaded(unreadable: true) }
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

    static func sha256Hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    // スクリプトは 1 本ずつ確認する。許可した「名前＋中身」の印（SHA-256）を、許可した分だけ覚える。
    // 名前か中身が 1 文字でも変われば別の印になり、また確認する（ファイル全体の一括許可はしない）
    static let approvedLimit = 200

    /// 名前と中身（全文）から作る印。境目をずらしても同じにならないよう、間に NUL（名前からは制御文字を除いてあるので入らない）を挟む
    static func scriptMark(_ e: LauncherEntry) -> String { sha256Hex(Data((e.name + "\u{0}" + e.target).utf8)) }
    static func needsApproval(mark: String, approved: [String]) -> Bool { !approved.contains(mark) }
    /// 許可を 1 つ足す（重ねない。上限を超えたら古いものから忘れる＝また確認するだけで、安全側）
    static func approved(adding mark: String, to list: [String]) -> [String] {
        Array((list.filter { $0 != mark } + [mark]).suffix(approvedLimit))
    }

    /// 確認ダイアログの本文。コマンドの全文は、本文ではなく下のスクロールできる文字欄に出す
    /// `fromClock`：クロックアクション（Clock.swift）から出すとき。許可の記録は、メニューとは別（ClockLogic.approvedKey）なので、そのことを言う
    static func approvalMessage(_ e: LauncherEntry, fromClock: Bool = false) -> String {
        let lines = e.target.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).count
        let remember = fromClock ? "クロックアクションでは、次から確認しません（「よく使うもの」のメニューからは、また確認します）" : "次から確認しません"
        var s = "「\(e.name)」を実行します。\n下の欄が、実行する内容の全文です（\(e.target.count) 文字・\(lines) 行。長いときは欄を動かして最後まで読めます）。\n「実行する」を押すと、名前も内容も変えないかぎり、\(remember)。内容が呼ぶほかのファイルの中身は、確かめません。"
        if hasBlankRun(e.target) { s += "\n空の行が続いています。欄を動かして、最後まで確かめてください。" }
        return s
    }

    /// 空（空白だけ）の行が n 行以上続いているか。先頭の 1 行だけが見えて、あとの内容が欄の外に隠れる書き方への注意（F1）
    static func hasBlankRun(_ text: String, atLeast n: Int = 5) -> Bool {
        var run = 0
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }) {
            if line.allSatisfy({ $0.isWhitespace }) { run += 1; if run >= n { return true } } else { run = 0 }
        }
        return false
    }

    /// 「書き方を見る」の文（X15。一覧は利用者が書くので、書ける種類と決まりをメニューから読めるようにする）
    static let helpText = """
    「よく使うもの」は、launcher.json に 1 件ずつ {"name": 表示名, "kind": 種類, "target": 中身} の形で書きます。
    種類（kind）は 4 つです。
    ・app … アプリの場所（例：/System/Applications/Calculator.app）
    ・folder … フォルダの場所（例：~/Downloads）
    ・url … ページの住所。https:// か http:// で始まるものだけ開きます
    ・script … 実行するコマンド（\(scriptLimit) 文字まで）。1 本ずつ、実行の前に全文を見せて確認します
    全部で \(maxCount) 件までです。読めなかった項目は飛ばして、メニューに件数を出します。
    """

    /// メニューに添える注意書き（読めなかった件数など）
    static func notices(_ l: Loaded) -> [String] {
        var out: [String] = []
        if l.unreadable { out.append("よく使うものの一覧を読めませんでした（大きすぎるか、書き方がちがいます）") }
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
    /// 確認ダイアログ（確認用アプリでは差し替えて、画面を止めない）。許可するなら true
    var confirmScript: (LauncherEntry) -> Bool = { LauncherBox.askConfirm($0) }
    /// 許可したスクリプトの印（名前＋中身の SHA-256）の配列。古い launcherApprovedHash（ファイル全体の一括許可）は読まない
    static let approvedKey = "launcherApproved"
    private var snapshot = LauncherLogic.Loaded()
    private var running: [Process] = []

    init(app: App) { self.app = app; super.init() }

    static var fileURL: URL { DeskpetPaths.support.appendingPathComponent("launcher.json") }

    /// 確認ダイアログの「コマンドの全文」欄：スクロールできる読み取り専用の文字欄（先頭だけ見せて残りを走らせる、を防ぐ）
    static func commandView(for e: LauncherEntry) -> NSScrollView {
        let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 440, height: 170))
        sv.hasVerticalScroller = true; sv.autohidesScrollers = false; sv.borderType = .bezelBorder
        let tv = NSTextView(frame: NSRect(origin: .zero, size: sv.contentSize))
        tv.isEditable = false; tv.isSelectable = true; tv.isRichText = false
        tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textContainerInset = NSSize(width: 4, height: 4)
        tv.autoresizingMask = [.width]; tv.isVerticallyResizable = true; tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.string = e.target
        sv.documentView = tv
        return sv
    }

    static func askConfirm(_ e: LauncherEntry, fromClock: Bool = false) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "「\(e.name)」を実行しますか？"
        a.informativeText = LauncherLogic.approvalMessage(e, fromClock: fromClock)
        a.accessoryView = commandView(for: e)
        a.addButton(withTitle: "実行する"); a.addButton(withTitle: "やめる")
        return a.runModal() == .alertFirstButtonReturn
    }

    /// 毎回読み直す（外から書き換えられても追従）。大きすぎるファイルは読まない
    @discardableResult
    func reload() -> LauncherLogic.Loaded {
        let url = Self.fileURL
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > LauncherLogic.maxFileSize {
            snapshot = LauncherLogic.Loaded(unreadable: true)
        } else {
            snapshot = LauncherLogic.load(try? Data(contentsOf: url))
        }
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
        let help = sub.addItem(withTitle: "書き方を見る", action: #selector(showHelp), keyEquivalent: ""); help.target = self
        let edit = sub.addItem(withTitle: "一覧を編集…", action: #selector(editList), keyEquivalent: ""); edit.target = self
        menu.addItem(withTitle: "よく使うもの", action: nil, keyEquivalent: "").submenu = sub
    }

    @objc private func pick(_ sender: NSMenuItem) { open(index: sender.tag) }

    // MARK: 開く
    /// 開けたら true。種類ごとの確かめは、開く直前にもう一度行う
    @discardableResult
    func open(index: Int) -> Bool {
        guard snapshot.entries.indices.contains(index) else { return false }
        return run(snapshot.entries[index])
    }

    /// 1 件を開く・走らせる。メニューからも、クロックアクション（Clock.swift）からも、同じ確かめ・同じ確認（コマンドは 1 本ずつ全文）を通る。
    /// 許可の記録の置き場（`approvalKey`）と確認の画面（`confirm`）は、呼ぶ側が選べる：メニューは既定（launcherApproved）、
    /// クロックは別の記録（clockApproved）と、クロック用の確認の画面。記録は、選んだ置き場だけを読み、選んだ置き場だけに書く
    @discardableResult
    func run(_ e: LauncherEntry, approvalKey: String = LauncherBox.approvedKey, confirm: ((LauncherEntry) -> Bool)? = nil) -> Bool {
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
        case "script": return runScript(e, approvalKey: approvalKey, confirm: confirm ?? confirmScript)
        default: return fail(e)
        }
    }

    private func fail(_ e: LauncherEntry) -> Bool {
        app?.speak((app?.line("launcher_fail", "開けませんでした。見つからないか、開けない場所です：") ?? "") + e.name)
        return false
    }

    /// スクリプト：/bin/zsh -c（ログインシェルにしない）。1 本ずつ、名前＋中身（全文）の印が許可済みでなければ、実行前に確認する。
    /// 見せた中身と走らせる中身は同じ `e`（メニューを開いたときに読んだ一覧のもの）
    private func runScript(_ e: LauncherEntry, approvalKey: String, confirm: (LauncherEntry) -> Bool) -> Bool {
        let mark = LauncherLogic.scriptMark(e)
        let approved = app?.defaults.stringArray(forKey: approvalKey) ?? []
        if LauncherLogic.needsApproval(mark: mark, approved: approved) {
            guard confirm(e) else { return false }
            app?.defaults.set(LauncherLogic.approved(adding: mark, to: approved), forKey: approvalKey)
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
        if let app, !app.quiet.holding { app.bubble.say("「\(e.name)」の実行を始めました。", near: app.petFrame, hold: 3) }
        return true
    }

    // MARK: 一覧を編集
    /// 書ける種類と決まりを見せる（X15）
    @objc func showHelp() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "よく使うものの書き方"
        a.informativeText = LauncherLogic.helpText
        a.addButton(withTitle: "閉じる")
        a.runModal()
    }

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
