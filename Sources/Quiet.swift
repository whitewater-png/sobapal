// 邪魔しないモード：画面共有中・全画面アプリが前面・集中モード（おやすみモード等）のあいだは黙る。
// 黙っている間の知らせ（app.speak）は預かって、終わったらまとめて出す。
// 判定は数秒おきに更新して覚えておく（holding は覚えた値を返すだけ）。権限ダイアログは出さない
import AppKit
import Darwin

// PURE-BEGIN
enum QuietPure {
    /// 前面アプリの窓の矩形（Cocoa 座標）が、ある画面の frame とほぼ一致するか。一致した画面の番号を返す
    static func fullScreenIndex(window: CGRect, screens: [CGRect], tol: CGFloat = 2) -> Int? {
        screens.firstIndex { s in
            abs(window.minX - s.minX) <= tol && abs(window.maxX - s.maxX) <= tol
                && abs(window.minY - s.minY) <= tol && abs(window.maxY - s.maxY) <= tol
        }
    }

    /// 預かった知らせを足す（同じ文は 1 つ・最大 max 件）。足したら true
    static func add(_ list: inout [String], _ text: String, max: Int = 8) -> Bool {
        guard !text.isEmpty, !list.contains(text), list.count < max else { return false }
        list.append(text)
        return true
    }

    /// 吹き出しは最大 8 行・幅 240pt（1 行に 17 字ほど）。見出し 1 行＋各項目が入る分だけ並べる
    static func combine(_ items: [String], maxLines: Int = 8, perLine: Int = 17, itemLimit: Int = 40) -> String {
        let head = "お知らせが \(items.count) 件ありました。"
        var out = [head], used = 1
        for t in items {
            let n = max(1, (t.count + perLine - 1) / perLine)
            if used + n > maxLines { break }
            out.append(t); used += n
        }
        return out.joined(separator: "\n")
    }

    /// 画面共有の見当（全プロセスの走査）は、Zoom が起動しているときだけ行う（案 3）
    static let zoomBundleID = "us.zoom.xos"
    static func needsProcessScan(bundleIDs: [String]) -> Bool { bundleIDs.contains(zoomBundleID) }

    /// 集中モードの Assertions.json：data[0] に storeAssertionRecords が 1 件以上あればオン。読めない形式なら nil（判定なし）
    static func focusOn(json: Data) -> Bool? {
        guard let obj = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let data = obj["data"] as? [Any] else { return nil }
        for e in data {
            if let d = e as? [String: Any], let r = d["storeAssertionRecords"] as? [Any], !r.isEmpty { return true }
        }
        return false
    }

    /// 全画面判定（CGWindowListCopyWindowInfo）を実行すべきか。
    /// 非表示中（concealed == true）はスキップ。前面アプリ/Space が変わったときは即時走査、変化がない間は everyN 回に 1 回へ間引く
    static func shouldScanWindows(frontChanged: Bool, tickIndex: Int, concealed: Bool, everyN: Int = 3) -> Bool {
        if concealed { return false }
        if frontChanged { return true }
        let n = max(1, everyN)
        return tickIndex % n == 0
    }
}
// PURE-END

final class QuietMode {
    weak var app: App?
    init(app: App) { self.app = app }

    var enabled: Bool {
        get { app?.defaults.object(forKey: "quiet") as? Bool ?? true }
        set {
            app?.defaults.set(newValue, forKey: "quiet")
            if newValue { refresh() } else { reason = nil; update() }
        }
    }
    /// いま黙っている理由（"画面共有" / "通話中" / "全画面" / "集中モード"）。黙っていなければ nil。覚えた値
    private(set) var reason: String?
    /// 通話中の判定（案 7）。マイク・カメラの使用状況の移り変わりを覚える
    let call = CallWatch()
    /// 通話中を理由にするか（設定 quietCall、既定 true）
    var callEnabled: Bool { app?.defaults.object(forKey: "quietCall") as? Bool ?? true }
    /// 確認用：Zoom が起動しているか（既定は NSWorkspace の一覧を見る。試験で差し替える）
    var zoomRunning: () -> Bool = {
        QuietPure.needsProcessScan(bundleIDs: NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
    }
    /// 全プロセスの走査（画面共有の見当）。確認用に差し替えられる
    var screenScan: () -> Bool = { QuietMode.screenSharing() }
    /// 確認用：全プロセスの走査を実際に行った回数（Zoom が起動していないときは増えない）
    private let scanLock = NSLock()
    private var scans = 0
    var scanCount: Int { scanLock.lock(); defer { scanLock.unlock() }; return scans }
    private func scanProcesses() -> Bool {
        scanLock.lock(); scans += 1; scanLock.unlock()
        return screenScan()
    }
    private var wasHolding = false
    private var pending: [(text: String, hold: TimeInterval?, lock: Bool, valid: (() -> Bool)?)] = []
    private var flushWork: DispatchWorkItem?
    private var timer: Timer?
    private var busy = false
    private var frontDirty = true
    private var windowTick = 0
    private var lastFullscreen = false
    private var workspaceObservers: [NSObjectProtocol] = []

    deinit {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { nc.removeObserver(obs) }
    }

    var holding: Bool { enabled && reason != nil }
    var pendingCount: Int { pending.filter { $0.valid?() ?? true }.count }       // 預かっている知らせの数（案 22：頭の上の「！」）。出す前に捨てられるもの（休憩の声かけ）は数えない

    var statusText: String? {
        guard holding, let r = reason else { return nil }
        return "邪魔しないモード中（\(r)）・お知らせ \(pending.count) 件"
    }

    func start() {
        timer?.invalidate()
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { nc.removeObserver(obs) }
        workspaceObservers = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ].map { name in
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.frontDirty = true
                self?.refreshSoon()
            }
        }
        frontDirty = true
        timer = app?.every(4) { [weak self] in self?.refresh() }
        refresh()
    }

    // MARK: 預かる・まとめて出す
    func keep(_ text: String, hold: TimeInterval?, lock: Bool, valid: (() -> Bool)? = nil) {
        guard let app else { return }
        guard holding else { app.presentNotice(text, hold: hold, lock: lock, valid: valid); return }   // 預けた直後に終わった場合
        // いま出せない分（「今日はもう言わない」の間など）は、同じ文を重ねる判定の材料から外すだけで、預かりからは消さない。
        // あとで有効に戻れば（言わない設定を戻す・目の休憩をオンに戻す）、そのまま出る。永久に無効な分は、出す直前（flush）で捨てる（L2）
        if pending.count >= 16 { pending = pending.filter { $0.valid?() ?? true } }      // 念のための上限（無効な分がたまり続けないように）
        var texts = pending.filter { $0.valid?() ?? true }.map { $0.text }
        if QuietPure.add(&texts, text) { pending.append((text, hold, lock, valid)) }
        app.fx.marksChanged()
    }

    private func update() {
        let now = holding
        if now && !wasHolding {
            flushWork?.cancel(); flushWork = nil
            // 出ている吹き出しは消す。上書き禁止の知らせ（メモなど）は、消す前に預かり直す
            if let b = app?.bubble, b.locked, let t = b.lockedText {
                keep(t, hold: max(10, b.lockedRemaining), lock: true)
            }
            app?.bubble.hide()
        } else if !now && wasHolding {
            scheduleFlush(after: enabled ? 1.0 : 0)
        }
        wasHolding = now
        app?.fx.marksChanged()
        app?.sessionDots.refreshVisibility()
    }

    private func scheduleFlush(after sec: TimeInterval) {
        flushWork?.cancel()
        guard !pending.isEmpty else { return }
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        flushWork = w
        if sec <= 0 { w.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + sec, execute: w) }
    }

    private func flush() {
        flushWork = nil
        guard let app, !holding, !pending.isEmpty else { return }
        // 出す直前に、今の状態で出してよいか確かめ直す（預けたあとに「今日はもう休憩を言わない」を選んだ・日が変わった、など。P1・P3）
        let items = pending.filter { $0.valid?() ?? true }; pending = []
        app.fx.marksChanged()
        guard !items.isEmpty else { return }
        // 別の道（隠れている間の預かり）へ回るときも、確かめ直しを引き継ぐ
        let carry: (() -> Bool)? = items.contains { $0.valid != nil } ? { items.contains { $0.valid?() ?? true } } : nil
        if items.count == 1 {
            app.presentNotice(items[0].text, hold: items[0].hold, lock: items[0].lock, valid: items[0].valid)
            return
        }
        let lines = items.map { Lines.clean($0.text, limit: 40) }.filter { !$0.isEmpty }
        let longest = items.compactMap { $0.hold }.max() ?? 0
        let hold = min(24, max(longest, 8 + Double(items.count) * 1.5))
        app.presentNotice(QuietPure.combine(lines), hold: hold, lock: items.contains { $0.lock }, valid: carry)
    }

    // MARK: 判定（4 秒おき）
    private var lastShareSetting = false
    func refreshSharingIfChanged() {
        let on = app?.defaults.bool(forKey:"petShareHide") == true
        if lastShareSetting != on { lastShareSetting = on; refresh() }
    }
    /// 機器の使用が変わったとき（CoreAudio / CoreMediaIO の通知）に呼ぶ。続けて来ても 0.3 秒に 1 回にまとめる
    private var soonWork: DispatchWorkItem?
    func refreshSoon() {
        guard soonWork == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.soonWork = nil; self?.refresh() }
        soonWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }
    /// 確認用：いますぐ見直す
    func refreshNow() { frontDirty = true; refresh() }
    /// 確認用：黙っている理由を外から与える（nil で解除）。次の見直し（refresh）で本物の判定に戻る
    func setReasonForTest(_ r: String?) { reason = r }

    private func refresh() {
        let shareHide = app?.defaults.object(forKey: "petShareHide") as? Bool ?? false
        guard enabled || shareHide else { reason = nil; update(); app?.mo.sharing = false; call.reset(); return }
        guard !busy, let app else { return }
        // 画面まわりはメインで読む。非表示中（shareHide オフ）はスキップし、前面変化が無い間は 3 回に 1 回（12 秒おき）へ間引く
        let scanWin = QuietPure.shouldScanWindows(frontChanged: frontDirty, tickIndex: windowTick, concealed: app.mo.concealed && !shareHide)
        if scanWin {
            lastFullscreen = fullScreenFront(app)
            frontDirty = false
            windowTick = 1
        } else {
            windowTick &+= 1
        }
        let fullscreen = lastFullscreen
        // 全プロセスの走査は Zoom が起動しているときだけ（案 3）。一覧はメインで読む
        let scanZoom = zoomRunning()
        let watchCall = enabled && callEnabled
        busy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let sharing = scanZoom ? self?.scanProcesses() ?? false : false
            let focus = Self.focusOn()
            let using = watchCall ? CallProbe.inUse() : nil          // 機器は開かない。読めなければ nil（不明）
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                if watchCall { self.call.feed(using) } else { self.call.reset() }
                // 優先：画面共有 > 通話中 > 集中モード > 全画面
                let inCall = watchCall && self.call.inCall
                let r = sharing ? "画面共有" : inCall ? "通話中" : focus ? "集中モード" : fullscreen ? "全画面" : nil
                self.reason = self.enabled ? r : nil
                self.update()
                app.mo.sharing = sharing           // 画面共有時の非表示（邪魔しないモードを切っていても判定する）
            }
        }
    }

    /// 前面アプリの layer 0 の窓がキャラのいる画面いっぱいか
    private func fullScreenFront(_ app: App) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let screen = app.petScreen, let mainH = NSScreen.screens.first?.frame.height,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let frames = NSScreen.screens.map { $0.frame }
        guard let mine = frames.firstIndex(of: screen.frame) else { return false }
        for d in list {
            guard (d[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  (d[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == front.processIdentifier,
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            let r = PerchGeo.cocoa(fromCG: cg, mainHeight: mainH)
            if QuietPure.fullScreenIndex(window: r, screens: frames) == mine { return true }
        }
        return false
    }

    /// 画面共有の見当：公開 API が無いので、共有中だけ動くプロセスの名前で見る（ブラウザ内の共有は見えない）
    private static let sharingProcesses: Set<String> = ["CptHost"]       // Zoom の画面共有中だけ出る

    private static func screenSharing() -> Bool {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return false }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard got > 0 else { return false }
        var name = [CChar](repeating: 0, count: 256)
        for pid in pids.prefix(Int(got)) where pid > 0 {
            let len = proc_name(pid, &name, UInt32(name.count))
            if len > 0, sharingProcesses.contains(String(cString: name)) { return true }
        }
        return false
    }

    /// 集中モード：DoNotDisturb の Assertions.json を読めれば読む。読めない・形式が違うなら「オフ」と同じ扱い
    private static func focusOn() -> Bool {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size < 2_000_000,
              let data = try? Data(contentsOf: url) else { return false }
        return QuietPure.focusOn(json: data) ?? false
    }
}
