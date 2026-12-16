// ダウンロードが終わったら知らせる（案 12・既定オフ）。
// ~/Downloads（試験では環境変数 DESKPET_DOWNLOADS_DIR で差し替え）を、設定 downloadNotice がオンのときだけ見る。
// 途中ファイル（.crdownload .part .partial .download .opdownload）が消えて、同じ名前の本体ができたら知らせる。
// 見るのは名前と大きさだけ（中身は読まない）。フォルダの変化の通知（DispatchSource）を使い、5 秒おきの見直しは保険
import AppKit

// PURE-BEGIN
enum DownloadPure {
    /// 途中ファイルの拡張子（小文字）。.download は Safari（フォルダ）
    static let partialExts = ["crdownload", "part", "partial", "download", "opdownload"]

    /// フォルダの一覧と、気にするファイルの大きさ
    struct Snapshot: Equatable {
        var names: Set<String>
        var sizes: [String: Int64]
        init(names: Set<String>, sizes: [String: Int64] = [:]) { self.names = names; self.sizes = sizes }
    }

    static func partialExt(_ name: String) -> String? {
        let e = (name as NSString).pathExtension.lowercased()
        return partialExts.contains(e) ? e : nil
    }

    /// 途中ファイルの名前から、できあがりの本体の名前。空になるなら nil
    static func finalName(_ partial: String) -> String? {
        guard partialExt(partial) != nil else { return nil }
        let f = (partial as NSString).deletingPathExtension
        return f.isEmpty ? nil : f
    }

    /// 大きさを調べる名前：いまある途中ファイルと、その本体、前にあった途中ファイルの本体（一覧にあるものだけ）
    static func interesting(names: [String], previousPartials: Set<String>) -> [String] {
        let present = Set(names)
        var out = Set<String>()
        for n in names where partialExt(n) != nil {
            out.insert(n)
            if let f = finalName(n), present.contains(f) { out.insert(f) }
        }
        for p in previousPartials {
            if let f = finalName(p), present.contains(f) { out.insert(f) }
        }
        return out.sorted()
    }

    /// 前後の一覧 → 終わったダウンロードの本体の名前（並べ替え済み）。
    /// 前にあった途中ファイルが消え、同じ名前の本体があり（前に無かった、または大きさが変わった）ものだけ
    static func completed(before: Snapshot, after: Snapshot) -> [String] {
        var out = Set<String>()
        for p in before.names where !p.hasPrefix(".") {
            guard let f = finalName(p), !after.names.contains(p), after.names.contains(f) else { continue }
            if before.names.contains(f), before.sizes[f] == after.sizes[f] { continue }      // 取り消しで空の仮ファイルが残っただけ
            out.insert(f)
        }
        return out.sorted()
    }

    /// 知らせの文。名前は 30 文字まで（Lines.clean）。空なら nil
    static func message(_ names: [String]) -> String? {
        guard let first = names.first else { return nil }
        let n = Lines.clean(first, limit: 30)
        return names.count == 1 ? "ダウンロードが終わりました：\(n)" : "ダウンロードが終わりました：\(n) ほか \(names.count - 1) 件"
    }
}
// PURE-END

final class DownloadWatch: NSObject {
    weak var app: App?
    private let queue = DispatchQueue(label: "deskpet.downloads", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var snapshot: DownloadPure.Snapshot?         // queue の上だけで触る
    private var dir: URL?
    private var scanScheduled = false                    // queue の上だけで触る
    private var active = false                           // queue の上だけで触る（止めた後に遅れて来た変化を捨てる）
    /// 確認用：知らせた回数と最後の文
    private(set) var noticeCount = 0
    private(set) var lastNotice = ""

    init(app: App) { self.app = app; super.init() }

    /// 設定 downloadNotice（既定 false）。オンのときだけフォルダを見る
    var enabled: Bool { app?.defaults.object(forKey: "downloadNotice") as? Bool ?? false }
    var running: Bool { source != nil }

    /// 見るフォルダ。試験では DESKPET_DOWNLOADS_DIR で一時フォルダに差し替わる
    static var folder: URL {
        if let p = ProcessInfo.processInfo.environment["DESKPET_DOWNLOADS_DIR"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// 設定に合わせて始める・止める（設定が変わったとき・起動時に呼ぶ）
    func apply() { enabled ? start() : stop() }

    func start() {
        guard source == nil else { return }
        let url = Self.folder
        let fd = open(url.path, O_EVTONLY)                // 開くだけ（読まない）。許可が無い・フォルダが無いときは何もしない
        guard fd >= 0 else { return }
        dir = url
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend, .link], queue: queue)
        src.setEventHandler { [weak self] in self?.scheduleScan() }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
        timer = app?.every(5) { [weak self] in self?.queue.async { self?.scan() } }      // 取りこぼしの保険
        queue.async { [weak self] in self?.active = true; self?.scan() }                  // 最初の一覧（基準。知らせない）
    }

    func stop() {
        source?.cancel(); source = nil
        timer?.invalidate(); timer = nil
        queue.async { [weak self] in self?.active = false; self?.snapshot = nil }
    }

    /// 続けて来た変化は 0.3 秒に 1 回にまとめる
    private func scheduleScan() {
        guard !scanScheduled else { return }
        scanScheduled = true
        queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.scan() }
    }

    private func take(previousPartials: Set<String>) -> DownloadPure.Snapshot? {
        guard let dir, let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return nil }
        var sizes: [String: Int64] = [:]
        for n in DownloadPure.interesting(names: names, previousPartials: previousPartials) {
            if let a = try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(n).path)[.size] as? NSNumber { sizes[n] = a.int64Value }
        }
        return DownloadPure.Snapshot(names: Set(names), sizes: sizes)
    }

    private func scan() {
        scanScheduled = false
        guard active else { return }
        let prevPartials = Set((snapshot?.names ?? []).filter { DownloadPure.partialExt($0) != nil })
        guard let now = take(previousPartials: prevPartials) else { return }
        defer { snapshot = now }
        guard let old = snapshot else { return }
        let done = DownloadPure.completed(before: old, after: now)
        guard let text = DownloadPure.message(done) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.enabled else { return }
            self.lastNotice = text; self.noticeCount += 1
            self.app?.speak(text)                          // 邪魔しないモード中は預かって、あとでまとめて出す
        }
    }
}
