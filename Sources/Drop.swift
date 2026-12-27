// ファイルをキャラに落とす：できあがるまで見張る／設定した動作を実行する／Finder で表示する
import AppKit
import AVFoundation
import UniformTypeIdentifiers

// MARK: 判定（純粋）
// PURE-BEGIN
/// 動作の 1 項目（actions.json）
struct DropAction: Equatable {
    var name: String
    var ext: [String]        // 小文字・ドットなし。空なら全部。"folder" はフォルダ
    var command: String

    /// 拡張子（とフォルダか）が合うか
    func matches(ext e: String, isFolder: Bool) -> Bool {
        if ext.isEmpty { return true }
        if isFolder { return ext.contains("folder") }
        return ext.contains(e.lowercased())
    }

    /// JSON のデータ → 動作の一覧。壊れていたら空（落ちない）
    static func parse(_ data: Data) -> [DropAction] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        var out: [DropAction] = []
        for item in arr.prefix(50) {
            guard let d = item as? [String: Any],
                  let name = d["name"] as? String, let cmd = d["command"] as? String else { continue }
            let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let c = cmd.trimmingCharacters(in: .whitespacesAndNewlines)
            if n.isEmpty || c.isEmpty { continue }
            var exts: [String] = []
            if let e = d["ext"] as? [Any] {
                exts = e.compactMap { ($0 as? String)?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }
                    .filter { !$0.isEmpty }
            }
            out.append(DropAction(name: n, ext: exts, command: c))
        }
        return out
    }

    /// 見本（実害のない安全な例だけ）
    static let sampleJSON = """
    [
      {
        "name": "長さを調べる",
        "ext": ["mov", "mp4", "m4v", "mkv", "wav", "mp3", "m4a"],
        "command": "ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 \\"$1\\" | awk '{printf \\"長さは %d 分 %02d 秒です\\\\n\\", $1/60, $1%60}'"
      },
      {
        "name": "縮小コピーを作る（横 1280）",
        "ext": ["mov", "mp4", "m4v", "mkv"],
        "command": "ffmpeg -nostdin -n -v error -i \\"$1\\" -vf scale=1280:-2 \\"${1:r}_1280.mp4\\""
      },
      {
        "name": "音声を WAV で抽出",
        "ext": ["mov", "mp4", "m4v", "mkv", "m4a", "mp3", "aac", "flac"],
        "command": "ffmpeg -nostdin -n -v error -i \\"$1\\" -vn -acodec pcm_s16le -ar 48000 \\"${1:r}.wav\\""
      },
      {
        "name": "音声を MP3 に変換（192k）",
        "ext": ["wav", "m4a", "flac", "aiff", "aif", "mov", "mp4", "m4v", "mkv"],
        "command": "ffmpeg -nostdin -n -v error -i \\"$1\\" -vn -b:a 192k \\"${1:r}.mp3\\""
      },
      {
        "name": "音量（LUFS）を調べる",
        "ext": ["mov", "mp4", "m4v", "mkv", "wav", "mp3", "m4a"],
        "command": "ffmpeg -nostdin -hide_banner -i \\"$1\\" -af ebur128=peak=true -f null - 2>&1 | awk '/I:/{i=$2} /Peak:/{p=$2} END{if(i!=\\"\\") printf \\"音量 %s LUFS / Peak %s dBFS\\\\n\\", i, p}'"
      },
      {
        "name": "画像を PNG に変換",
        "ext": ["jpg", "jpeg", "webp", "heic", "tiff", "tif", "bmp", "gif"],
        "command": "[ -e \\"${1:r}.png\\" ] && { echo \\"同じ名前の PNG が既にあります\\"; exit 1; }; sips -s format png \\"$1\\" --out \\"${1:r}.png\\""
      }
    ]

    """
}

/// 完成の判定：サイズが 3 回続けて変わらなければ完成。消えたら failed
struct FinishJudge {
    enum Result: Equatable { case waiting, finished, vanished }
    private var last: UInt64? = nil
    private var same = 0

    /// size = nil はファイルが無い（落とした直後は必ずあるので、無ければ消えたと見なす）
    mutating func feed(_ size: UInt64?) -> Result {
        guard let s = size else { return .vanished }
        same = (s > 0 && s == last) ? same + 1 : 0
        last = s
        return same >= 3 ? .finished : .waiting
    }
}

/// 出力の最後の 4KB だけ持つ
struct TailBuffer {
    private(set) var data = Data()
    let limit: Int
    init(limit: Int = 4096) { self.limit = limit }
    mutating func append(_ d: Data) {
        data.append(d)
        if data.count > limit { data = data.suffix(limit) }
    }
    /// 最後の空でない 1 行
    var lastLine: String {
        let s = String(decoding: data, as: UTF8.self)
        let lines = s.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.last ?? ""
    }
}
// PURE-END

// 見本（実害のない例だけ）
private let sampleActions = DropAction.sampleJSON

final class DropBox {
    weak var app: App?

    private final class Watch {
        var url: URL?
        var judge = FinishJudge()
        var timer: Timer?
        var ticks = 0
        var busy = false
        var space = FreeSpaceGuard()          // 保存先の空きが 5 GB を切ったら 1 回だけ知らせる（案 9）
        let name: String, session: String
        init(name: String, session: String) { self.name = name; self.session = session }
    }
    private var watches: [ObjectIdentifier: Watch] = [:]
    private var runCount = 0
    private var running = 0
    private var menuFiles: [URL] = []

    init(app: App) { self.app = app }

    static var actionsURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deskpet/actions.json")
    }

    /// 見張り・実行中の件数
    var statusText: String? {
        let w = watches.count
        if w == 0 && running == 0 { return nil }
        var parts: [String] = []
        if w > 0 { parts.append("見張り \(w)") }
        if running > 0 { parts.append("実行中 \(running)") }
        return "ドロップ：" + parts.joined(separator: "・")
    }

    // MARK: 受け取り
    func handle(_ urls: [URL]) {
        guard let app = app else { return }
        let files = urls.filter { $0.isFileURL }
        guard !files.isEmpty else { return }
        app.scene.play(.jumping, loops: 1)
        menuFiles = files
        popUpMenu(for: files)
    }

    private func isFolder(_ u: URL) -> Bool {
        (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }

    private func loadActions() -> [DropAction] {
        guard let size = (try? Self.actionsURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              size <= 256_000, let data = try? Data(contentsOf: Self.actionsURL) else { return [] }
        return DropAction.parse(data)
    }

    private func popUpMenu(for files: [URL]) {
        guard let app = app, let view = app.view else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let multi = files.count > 1
        let first = files[0]
        let label = multi ? "\(files.count) 件" : Lines.clean(first.lastPathComponent, limit: 24)
        let head = NSMenuItem(title: label, action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)

        add(menu, "ポケットに預ける") { [weak app] in app?.pocket.stash(files) }
        add(menu, "サイズが落ち着いたら知らせる（推定）") { [weak self] in files.forEach { self?.startWatch($0) } }

        // 動作は 1 件だけ落としたときに出す（$1 に渡すのは 1 つだけなので）
        if !multi {
            let folder = isFolder(first)
            let ext = first.pathExtension
            if !folder && LocalOCRLogic.isImage(url: first) {
                add(menu, "文字を読み取る（OCR）") { [weak app] in app?.localOCR.recognize(url: first) }
            }
            if !folder { add(menu, "ファイル情報を見る") { [weak self] in self?.inspect(first) } }
            for a in loadActions() where a.matches(ext: ext, isFolder: folder) {
                add(menu, Lines.clean(a.name, limit: 40)) { [weak self] in self?.run(a, on: first) }
            }
        }
        add(menu, "Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting(files) }
        menu.addItem(.separator())
        add(menu, "ドロップの動作を設定…") { [weak self] in self?.openSettings() }

        // マウス位置（画面座標）→ view のローカル座標
        let screenPt = NSEvent.mouseLocation
        var local = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        if let w = view.window {
            let inWin = w.convertPoint(fromScreen: screenPt)
            local = view.convert(inWin, from: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        menu.popUp(positioning: nil, at: local, in: view)
    }

    private final class Action: NSObject {
        let f: () -> Void
        init(_ f: @escaping () -> Void) { self.f = f }
        @objc func fire() { f() }
    }
    private var keep: [Action] = []      // メニュー項目は target を弱く持つので、ここで保つ

    private func add(_ menu: NSMenu, _ title: String, _ f: @escaping () -> Void) {
        let a = Action(f)
        keep.append(a)
        if keep.count > 64 { keep.removeFirst(keep.count - 64) }
        let item = NSMenuItem(title: title, action: #selector(Action.fire), keyEquivalent: "")
        item.target = a
        item.representedObject = a
        menu.addItem(item)
    }

    private var recent: [URL] = []
    func rememberExport(_ url: URL) {
        recent.removeAll { $0 == url }; recent.insert(url, at: 0)
        recent = Array(recent.prefix(6))
    }
    func fillJobs(_ menu: NSMenu) {
        for (id,w) in watches.sorted(by: { $0.value.name < $1.value.name }) {
            add(menu, "見張りを解除：" + w.name) { [weak self, weak w] in
                guard let self, let w, self.watches[id] === w else { return }
                self.endWatch(id); self.app?.signals.inject("idle", session: w.session)
            }
        }
        for file in recent {
            let row = menu.addItem(withTitle: "サイズ安定：" + Lines.clean(file.lastPathComponent, limit: 32), action: nil, keyEquivalent: "")
            let sub = NSMenu(); row.submenu = sub
            add(sub, "Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            add(sub, "ファイル情報を見る") { [weak self] in self?.inspect(file) }
            if let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .movie) {
                add(sub, "QuickTime Player で開く") {
                    guard let player = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.QuickTimePlayerX") else { NSSound.beep(); return }
                    NSWorkspace.shared.open([file], withApplicationAt: player, configuration: .init(), completionHandler: nil)
                }
            }
        }
    }
    private func inspect(_ file: URL) {
        Task { @MainActor [weak self] in
            let info = try? file.resourceValues(forKeys:[.fileSizeKey,.volumeAvailableCapacityKey])
            var fields = [String]()
            if let size = info?.fileSize { fields.append(ByteCountFormatter.string(fromByteCount:Int64(size), countStyle:.file)) }
            if let free = info?.volumeAvailableCapacity { fields.append("空き " + ByteCountFormatter.string(fromByteCount:Int64(free), countStyle:.file)) }
            if UTType(filenameExtension:file.pathExtension)?.conforms(to:.movie) == true {
                let asset = AVURLAsset(url:file)
                if let seconds = try? await asset.load(.duration).seconds, seconds.isFinite { fields.append(String(format:"%.1f 秒",seconds)) }
                if let track = try? await asset.loadTracks(withMediaType:.video).first, let size = try? await track.load(.naturalSize), let transform = try? await track.load(.preferredTransform) {
                    let frame = size.applying(transform)
                    fields.append(String(format:"%.0f × %.0f",abs(frame.width),abs(frame.height)))
                }
            }
            self?.app?.speak(fields.isEmpty ? "情報を読み取れませんでした。" : fields.joined(separator:" ・ "),hold:12)
        }
    }
    // MARK: 見張り
    private func sizeOf(_ url: URL) -> UInt64? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return nil }
        if !isDir.boolValue {
            return (try? fm.attributesOfItem(atPath: url.path)[.size] as? UInt64) ?? 0
        }
        // フォルダは浅く 1 階層・最大 2000 件の合計
        guard let items = try? fm.contentsOfDirectory(atPath: url.path) else { return 0 }
        var total: UInt64 = 0
        for n in items.prefix(2000) {
            let p = url.appendingPathComponent(n).path
            if let s = (try? fm.attributesOfItem(atPath: p)[.size] as? UInt64) ?? nil { total &+= s }
        }
        return total
    }

    private func startWatch(_ url: URL) {
        guard let app = app else { return }
        let name = Lines.clean(url.lastPathComponent, limit: 40)
        guard !watches.values.contains(where: { $0.url == url }) else { app.speak("すでに見張っています。"); return }
        let w = Watch(name: name, session: "drop:" + UUID().uuidString)
        w.url = url
        if let free = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free < 10_000_000_000 {
            app.speak("この保存先の空き容量は10 GB未満です。")
        }
        w.space = FreeSpaceGuard(startFree: DiskGuard.free(url))
        let id = ObjectIdentifier(w)
        watches[id] = w
        app.signals.inject("work", session: w.session)
        w.timer = app.every(2) { [weak self, weak w] in
            guard let self = self, let w = w, !w.busy else { return }
            w.busy = true
            DispatchQueue.global(qos: .utility).async { [weak self, weak w] in
                let size = self?.sizeOf(url)
                let free = DiskGuard.free(url)
                DispatchQueue.main.async { [weak self, weak w] in
                    guard let self = self, let w = w, self.watches[id] != nil else { return }
                    w.busy = false
                    w.ticks += 1
                    if let lv = w.space.feed(free: free) { self.app?.speak(lv == .under1 ? (self.app?.line("disk_low1", "保存先の空きが 1 GB を切りました。") ?? "") : (self.app?.line("disk_low5", "保存先の空きが 5 GB を切りました。") ?? ""), hold: 12, lock: true) }   // S2：1 回きりの知らせなので、メモ・予定の吹き出しが出ている間でも捨てられない（lock: true）
                    switch w.judge.feed(size) {
                    case .waiting:
                        if w.ticks % 150 == 0 { self.app?.signals.inject("work", session: w.session) }   // 5 分おき
                    case .finished:
                        self.endWatch(id)
                        self.rememberExport(url)
                        self.app?.signals.inject("idle", session: w.session)
                        self.app?.speak("\(w.name) のサイズが安定しました。書き出し結果を確認してください。")
                    case .vanished:
                        self.endWatch(id)
                        self.app?.signals.inject("failed", text: "\(w.name) が見つからなくなりました。", session: w.session)
                    }
                }
            }
        }
    }

    private func endWatch(_ id: ObjectIdentifier) {
        watches[id]?.timer?.invalidate()
        watches[id] = nil
    }

    // MARK: 動作の実行
    private func run(_ a: DropAction, on file: URL) {
        guard let app = app else { return }
        runCount += 1
        let name = Lines.clean(a.name, limit: 30)
        let session = "drop:\(name):\(runCount)"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", a.command, "deskpet", file.path]          // ファイルは $1。文字列に埋め込まない
        p.currentDirectoryURL = file.deletingLastPathComponent()
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        app.signals.inject("work", session: session)
        do { try p.run() } catch {
            app.signals.inject("failed", text: "\(name) を始められませんでした。", session: session)
            return
        }
        running += 1
        let alive = app.every(300) { [weak app] in app?.signals.inject("work", session: session) }
        let fh = pipe.fileHandleForReading
        let lock = NSLock()
        var tail = TailBuffer()
        DispatchQueue.global(qos: .utility).async {
            while true {                                     // 大量に出ても読み続ける（詰まらせない）
                let chunk = fh.availableData
                if chunk.isEmpty { break }
                lock.lock(); tail.append(chunk); lock.unlock()
            }
        }
        // 終わりは本体の終了で決める（孫プロセスがパイプを持ったまま残っても、読み終わりを待たない）
        p.terminationHandler = { [weak self] p in
            Thread.sleep(forTimeInterval: 0.2)               // 最後の出力を読み取る猶予
            let code = p.terminationStatus
            lock.lock(); let last = tail.lastLine; lock.unlock()
            let line = Lines.clean(last, limit: 200)
            DispatchQueue.main.async {
                alive.invalidate()
                guard let self = self else { return }
                self.running = max(0, self.running - 1)
                if code == 0 {
                    let base = "\(name) が終わりました。"
                    self.app?.signals.inject("done", text: line.isEmpty ? base : base + line, session: session)
                } else {
                    self.app?.signals.inject("failed", text: "\(name) がうまくいきませんでした（コード \(code)）。", session: session)
                }
            }
        }
    }

    // MARK: 設定ファイル
    private func openSettings() {
        let url = Self.actionsURL
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {                 // 既にあれば絶対に上書きしない
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? sampleActions.write(to: url, atomically: true, encoding: .utf8)
        }
        NSApp.activate(ignoringOtherApps: true)
        NSWorkspace.shared.open(url)
    }
}