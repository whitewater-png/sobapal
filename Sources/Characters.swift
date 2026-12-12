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

    /// 並べるファイル名（webp / png のみ・名前順・最大 30 件）
    static func list(_ names: [String]) -> [String] {
        let ok = names.filter { n in
            let e = (n as NSString).pathExtension.lowercased()
            return isSafe(n) && (e == "webp" || e == "png")
        }
        return Array(ok.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(maxFiles))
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
        let url: URL
        if name.isEmpty {
            guard let u = Bundle.main.url(forResource: "sheet", withExtension: "webp") else { return warn() }
            url = u
        } else {
            guard CharacterNames.isSafe(name) else { return warn() }
            url = folder.appendingPathComponent(name)
            guard usable(url) else { return warn() }
        }
        guard app.reloadSheet(url) else { return warn() }
        if name.isEmpty { app.defaults.removeObject(forKey: key) } else { app.defaults.set(name, forKey: key) }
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
