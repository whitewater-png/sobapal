// キャラの切り替え：~/Library/Application Support/deskpet/characters/ の *.webp *.png を選べる
// 「いつもの」は .app の中の sheet.webp。選んだものは defaults "character" にファイル名で覚える
import AppKit

// PURE-BEGIN
enum CharacterNames {
    static let maxFiles = 30
    static let maxBytes = 64 * 1024 * 1024

    /// ファイル名として安全か（フォルダの外を指す名前は不可）
    static func isSafe(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("..") && !name.hasPrefix(".")
    }

    /// 表情の絵（案 30。<名前>.faces.webp / .png）はキャラの絵ではない：一覧には出さない
    static func isFacesArt(_ name: String) -> Bool { name.lowercased().contains(".faces.") }

    /// 並べるファイル名（webp / png のみ・名前順・最大 30 件。表情の絵は除く）
    static func list(_ names: [String]) -> [String] {
        let ok = names.filter { n in
            let e = (n as NSString).pathExtension.lowercased()
            return isSafe(n) && (e == "webp" || e == "png") && !isFacesArt(n)
        }
        return Array(ok.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(maxFiles))
    }

    /// シートの形。8/16 列 × 9/11 行で、1 コマの縦横比が 192:208（±1 %）、倍率（192 に対する 1 コマの幅）が 0.5〜2 倍。
    /// ちょうど 1 倍・2 倍でなくても通す（画像作成ツールの出力は 1824×2223 のように半端な大きさになる）。
    /// 上限 2 倍は従来と同じ：メモリの使い方は変わらない。形が違えば nil
    static func sheetShape(width: Int, height: Int) -> (cols: Int, rows: Int, scale: Double)? {
        guard width > 0, height > 0 else { return nil }
        for c in [8, 16] {
            for r in [9, 11] {
                let s = Double(width) / (192.0 * Double(c))
                let aspect = (Double(width) / Double(c)) / (Double(height) / Double(r))     // 1 コマの 幅 / 高さ
                if s >= 0.5 && s <= 2.0 && abs(aspect / (192.0 / 208.0) - 1) <= 0.01 { return (c, r, s) }
            }
        }
        return nil
    }

    /// シートの先頭コマの範囲（左上原点）。形が違えば nil
    static func firstCell(width: Int, height: Int) -> CGRect? {
        guard let sh = sheetShape(width: width, height: height) else { return nil }
        return CGRect(x: 0, y: 0, width: 192 * sh.scale, height: 208 * sh.scale)
    }

    /// 取り込むときの保存名（フォルダ部分を除く）。webp/png 以外や危険な名前は nil
    static func importName(_ path: String) -> String? {
        let n = (path as NSString).lastPathComponent
        return list([n]).first
    }

    /// メニューに出す名前（拡張子なし）
    static func title(_ file: String) -> String { (file as NSString).deletingPathExtension }
}
// PURE-END

final class CharacterShelf: NSObject {
    weak var app: App?
    init(app: App) { self.app = app }

    private let key = "character"
    private var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deskpet/characters", isDirectory: true)
    }
    private var chosen: String? {
        guard let n = app?.defaults.string(forKey: key), CharacterNames.isSafe(n) else { return nil }
        return n
    }

    /// 起動時に使う絵。選んだものが無い・見つからない・大きすぎるなら nil（いつもの）
    func startURL() -> URL? {
        guard let n = chosen else { return nil }
        let u = folder.appendingPathComponent(n)
        return usable(u) ? u : nil
    }

    private func usable(_ u: URL) -> Bool {
        guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              v.isRegularFile == true, let s = v.fileSize else { return false }
        return s <= CharacterNames.maxBytes
    }

    private func files() -> [String] {
        CharacterNames.list((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    }

    // MARK: Companion から使う
    var chosenName: String? { chosen }
    func fileNames() -> [String] { files() }

    /// 今使っている絵（いつもの＝.app の中）
    func currentURL() -> URL? { startURL() ?? Bundle.main.url(forResource: "sheet", withExtension: "webp") }

    /// 名前（"" ＝ いつもの）の絵の URL。読めないなら nil
    func url(for name: String) -> URL? {
        if name.isEmpty { return Bundle.main.url(forResource: "sheet", withExtension: "webp") }
        guard CharacterNames.isSafe(name) else { return nil }
        let u = folder.appendingPathComponent(name)
        return usable(u) ? u : nil
    }

    /// 実シートの先頭コマ（待機の絵）を切り出す。読めなければ nil
    func previewImage(for name: String, height: CGFloat = 160) -> NSImage? {
        guard let u = url(for: name), let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let r = CharacterNames.firstCell(width: img.width, height: img.height),
              let cut = img.cropping(to: r.integral) else { return nil }
        return NSImage(cgImage: cut, size: NSSize(width: height * 192 / 208, height: height))
    }

    /// 絵を選ぶ（"" ＝ いつもの）。成功で true
    @discardableResult
    func select(_ name: String) -> Bool {
        guard let app, let url = url(for: name), app.reloadSheet(url) else { return false }
        if name.isEmpty { app.defaults.removeObject(forKey: key) } else { app.defaults.set(name, forKey: key) }
        return true
    }

    /// 好きな絵ファイルを characters フォルダへコピーして使えるようにする。形が読めないものは断る。戻り値は保存名
    func importFile(_ src: URL) -> String? {
        guard let name = CharacterNames.importName(src.path),
              let v = try? src.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              v.isRegularFile == true, let s = v.fileSize, s <= CharacterNames.maxBytes,
              let isrc = CGImageSourceCreateWithURL(src as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(isrc, 0, nil),
              CharacterNames.firstCell(width: img.width, height: img.height) != nil else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dst = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: dst.path) { return nil }      // 既存は上書きしない
        guard (try? FileManager.default.copyItem(at: src, to: dst)) != nil else { return nil }
        return name
    }

    func fillMenu(_ menu: NSMenu) {
        let sub = NSMenu()
        let cur = chosen
        let usual = NSMenuItem(title: "いつもの", action: #selector(pick(_:)), keyEquivalent: "")
        usual.target = self; usual.representedObject = ""
        usual.state = cur == nil ? .on : .off
        sub.addItem(usual)
        for f in files() {
            let it = NSMenuItem(title: CharacterNames.title(f), action: #selector(pick(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = f
            it.state = f == cur ? .on : .off
            sub.addItem(it)
        }
        sub.addItem(.separator())
        let open = NSMenuItem(title: "キャラのフォルダを開く…", action: #selector(openFolder), keyEquivalent: "")
        open.target = self
        sub.addItem(open)
        let top = NSMenuItem(title: "キャラを選ぶ", action: nil, keyEquivalent: "")
        top.submenu = sub
        menu.addItem(top)
    }

    @objc private func pick(_ sender: NSMenuItem) {
        guard let app, let name = sender.representedObject as? String else { return }
        guard name.isEmpty || CharacterNames.isSafe(name) else { return warn() }
        guard select(name) else { return warn() }
        app.scene.play(.jumping, loops: 1)
        app.speak(app.line("character_changed", "着替えました。"))
    }

    private func warn() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "この絵は読めませんでした。"
        a.informativeText = "8 列（または 16 列）× 9 行か 11 行、1 コマ 192×208 かその 2 倍の画像が必要です。"
        a.runModal()
    }

    @objc private func openFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}
