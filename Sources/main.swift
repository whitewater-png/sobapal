// デスクトップキャラの試作（Swift + SpriteKit・1ファイル）
// 使い方: ./build.sh で build/deskpet.app を作る（README 参照）
// シートは 8 列 × 9 行か 11 行（1 コマ 192×208 またはその 2 倍）。ChatGPT Pets / TONARI と同じ並び
import AppKit
import ServiceManagement
import SpriteKit

let petHeight: CGFloat = 150                       // 画面上の高さ（pt）

// MARK: - アニメシート
struct Sheet {
    static let cols = 8, cellW = 192.0, cellH = 208.0
    let rows: Int                                  // 9 行、または視線つきの 11 行（10・11 行目は 16 方向を見る絵）
    let width: Int, height: Int
    let alpha: [UInt8]                             // クリック判定用。y=0 が画像の上端
    let frames: [[SKTexture]]                      // [行][コマ]。毎コマ作り直さないよう先に切り出す

    /// 表示する大きさまで縮めて持つ（2 倍シートを原寸で持つと数十 MB になる）
    init?(url: URL, pointHeight: CGFloat, backingScale: CGFloat) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        // 大きさを先に確かめる（信頼できないファイルで巨大な確保や行のずれを起こさない）
        let s = Double(img.width) / (Self.cellW * Double(Self.cols))
        let n = Double(img.height) / (Self.cellH * s)
        guard s == 1 || s == 2, n == 9 || n == 11 else { return nil }
        rows = Int(n)

        let cellH = Int((pointHeight * backingScale).rounded())
        let cellW = Int((Double(cellH) * Self.cellW / Self.cellH).rounded())
        width = cellW * Self.cols; height = cellH * rows
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = ctx.makeImage() else { return nil }
        alpha = alphaMap(small)

        let tex = SKTexture(cgImage: small)
        let w = 1.0 / Double(Self.cols), h = 1.0 / Double(rows)
        // SpriteKit のテクスチャ座標は左下が原点。上から r 行目を下から数え直す
        frames = (0..<rows).map { r in
            (0..<Self.cols).map { c in
                let t = SKTexture(rect: CGRect(x: Double(c) * w, y: 1 - Double(r + 1) * h, width: w, height: h), in: tex)
                t.filteringMode = .linear
                return t
            }
        }
    }

    /// そのコマのその位置が不透明か（u, v は 0〜1、左上原点）
    func opaque(row r: Int, col c: Int, u: Double, v: Double) -> Bool {
        guard (0..<1).contains(u), (0..<1).contains(v) else { return false }
        let x = Int((Double(c) + u) * Double(width) / Double(Self.cols))
        let y = Int((Double(r) + v) * Double(height) / Double(rows))
        guard x < width, y < height else { return false }
        return alpha[y * width + x] > 40
    }
}

/// 形式の違い（RGBA/BGRA など）を気にしなくてよいよう、アルファだけの画像に描き直す
private func alphaMap(_ img: CGImage) -> [UInt8] {
    var a = [UInt8](repeating: 0, count: img.width * img.height)
    a.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data: buf.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8,
                            bytesPerRow: img.width, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    }
    return a   // CGContext のメモリは上の行から並ぶので、そのまま y=0 が画像の上端
}

// MARK: - 動き（行の順はシートと同じ。各コマの長さは秒）
enum Motion: CaseIterable {
    case idle, right, left, waving, jumping, failed, waiting, work, review
    var row: Int { Motion.allCases.firstIndex(of: self)! }
    var frames: [Double] {
        switch self {
        case .idle: return [0.28, 0.11, 0.11, 0.14, 0.14, 0.32]
        case .right, .left: return Array(repeating: 0.078, count: 8)
        case .waving: return [0.13, 0.13, 0.13, 0.17]
        case .jumping: return [0.11, 0.09, 0.17, 0.09, 0.15]
        case .failed: return Array(repeating: 0.17, count: 7) + [0.3]
        case .waiting, .work, .review: return Array(repeating: 0.15, count: 6)
        }
    }
    var walking: Bool { self == .right || self == .left }
}

// MARK: - キャラ
final class PetScene: SKScene {
    let sheet: Sheet
    let body = SKSpriteNode()
    private(set) var motion = Motion.idle
    private(set) var col = 0
    /// 何もしていないときに戻る動き（Claude Code が作業中なら work など。App.updateRest が決める）
    private(set) var rest = Motion.idle
    private var oneShot = false                    // 回数つきで再生中（終わると rest に戻る）
    private var shown = (row: 0, col: 0)           // いま貼っている絵（クリック判定はこれで見る）
    /// 視線（0=真上から時計回りに 16 方向）。11 行シートの idle のときだけ 10・11 行目の絵に差し替える
    var gaze: Int? { didSet { if gaze != oldValue { show(motion, col) } } }

    init(sheet: Sheet, size: CGSize) {
        self.sheet = sheet
        super.init(size: size)
        backgroundColor = .clear
        scaleMode = .resizeFill
        body.anchorPoint = CGPoint(x: 0.5, y: 0)      // 足もとを支点に（つぶす演出が自然になる）
        body.position = CGPoint(x: size.width / 2, y: 0)
        body.size = size
        body.texture = sheet.frames[0][0]
        addChild(body)
        play(.idle)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// コマごとに長さが違うので animate(with:) ではなく「貼る→待つ」を並べる
    func play(_ m: Motion, loops: Int = 0, then: Motion? = nil) {
        let changed = m != motion
        motion = m
        oneShot = loops > 0
        body.removeAction(forKey: "anim")
        let steps = m.frames.enumerated().flatMap { (c, d) -> [SKAction] in
            [.run { [weak self] in self?.show(m, c) }, .wait(forDuration: d)]
        }
        let once = SKAction.sequence(steps)
        if loops > 0 {
            body.run(.sequence([.repeat(once, count: loops), .run { [weak self] in
                guard let self else { return }
                self.play(then ?? self.rest)
            }]), withKey: "anim")
        } else {
            body.run(.repeatForever(once), withKey: "anim")
        }
        if changed { squash() }
    }

    private func show(_ m: Motion, _ c: Int) {
        col = c
        if m == .idle, let g = gaze, sheet.rows >= 11 { shown = (9 + g / 8, g % 8) } else { shown = (m.row, c) }
        body.texture = sheet.frames[shown.row][shown.col]
    }

    /// 戻り先の動きを変える。いま戻り先を見せているときだけ、すぐ切り替える（手を振っている途中などは邪魔しない）
    func setRest(_ m: Motion) {
        guard m != rest else { return }
        let showingRest = motion == rest && !oneShot
        rest = m
        if showingRest { play(m) }
    }

    func squash(_ k: CGFloat = 0.07) {
        body.run(.sequence([
            .group([.scaleX(to: 1 + k, duration: 0.08), .scaleY(to: 1 - k * 1.2, duration: 0.08)]),
            .group([.scaleX(to: 1 - k * 0.5, duration: 0.12), .scaleY(to: 1 + k * 0.6, duration: 0.12)]),
            .group([.scaleX(to: 1, duration: 0.15), .scaleY(to: 1, duration: 0.15)]),
        ]), withKey: "squash")
    }

    /// 窓の中の点（左下原点）が、いま表示中の絵の上か（つぶす演出の数 % のずれは無視）
    func hits(_ p: CGPoint) -> Bool {
        sheet.opaque(row: shown.row, col: shown.col, u: p.x / size.width, v: 1 - p.y / size.height)
    }
}

// MARK: - 窓（キャラの大きさだけの透明パネル。歩くときは窓ごと動かす）
final class PetPanel: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false                   // NSPanel の既定は true。メニューを開いた後に消えないように
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }       // 前のアプリからフォーカスを奪わない
}

final class PetView: SKView {
    var onDragStart: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onClick: (() -> Void)?
    var menuProvider: (() -> NSMenu)?
    private(set) var dragging = false
    private var grab: CGPoint?, start: CGPoint = .zero

    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }   // 非アクティブでも最初のクリックを受ける
    override func mouseDown(with e: NSEvent) { grab = e.locationInWindow; start = NSEvent.mouseLocation; dragging = false }
    override func mouseDragged(with e: NSEvent) {
        guard let g = grab, let w = window else { return }
        let m = NSEvent.mouseLocation
        if !dragging {
            guard hypot(m.x - start.x, m.y - start.y) > 4 else { return }   // 手ぶれはクリックとして扱う
            dragging = true; onDragStart?()
        }
        w.setFrameOrigin(CGPoint(x: m.x - g.x, y: m.y - g.y))
    }
    override func mouseUp(with e: NSEvent) {
        grab = nil
        if dragging { dragging = false; onDragEnd?() } else { onClick?() }
    }
    override func rightMouseDown(with e: NSEvent) {
        if let m = menuProvider?() { NSMenu.popUpContextMenu(m, with: e, for: self) }
    }
}

// MARK: - アプリ
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var panel: PetPanel!
    var view: PetView!
    var scene: PetScene!
    let bubble = BubblePanel()
    var lines = Lines(url: nil)
    var hitTimer: Timer?
    var idleTimer: Timer?
    var chatTimer: Timer?
    var strollTimer: Timer?
    var nextChat = Date()
    var item: NSStatusItem!
    let defaults = UserDefaults.standard
    // 追加機能（それぞれ別ファイル）。App を弱参照で持ち、App の口（speak・line・every・updateRest など）だけを使う
    lazy var signals = SignalCenter(app: self)     // Signals.swift  Claude Code・見張りコマンドからの合図
    lazy var pomodoro = Pomodoro(app: self)        // Pomodoro.swift
    lazy var macWatch = MacWatch(app: self)        // MacWatch.swift Mac の調子
    lazy var perch = Perch(app: self)              // Perch.swift    窓のふちに乗る
    lazy var memos = MemoBox(app: self)            // Memo.swift     メモを預ける
    lazy var chat = Chat(app: self)                // Chat.swift     ローカル LLM と会話
    var gazeFar = true, gazeNoticeAt = Date.distantPast

    var gazeOn: Bool {
        get { defaults.object(forKey: "gaze") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "gaze") }
    }

    var chatty: Bool {
        get { defaults.object(forKey: "chatty") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "chatty") }
    }
    /// ログイン項目は .app から起動したときだけ扱える（裸の実行ファイルでは登録先がない）
    var inBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    /// 登録するのは「入れた場所」の app だけ。build/ の app を登録すると、作り直したときに壊れる
    var installed: Bool {
        let dir = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL.path
        return inBundle && [NSHomeDirectory() + "/Applications", "/Applications"].contains(dir)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "--login-status" {                 // 確認用：ログイン項目の状態を表示して終わる
            print(inBundle ? "\(SMAppService.mainApp.status.rawValue) (0=未登録 1=有効 2=承認待ち 3=見つからない)" : "not-in-bundle")
            exit(0)
        }
        // シートと台詞は .app の中のものを使う。開発中は引数・assets/ のものを使う
        let sheetURL = args.first.map { URL(fileURLWithPath: $0) }
            ?? Bundle.main.url(forResource: "sheet", withExtension: "webp")
        lines = Lines(url: Bundle.main.url(forResource: "lines", withExtension: "json")
                      ?? URL(fileURLWithPath: "assets/lines.json"))

        // NSScreen.main は「いまキーボードがある画面」。メニューバーのある画面（screens.first）に出す
        let screen = NSScreen.screens.first
        guard let sheetURL, let sheet = Sheet(url: sheetURL, pointHeight: petHeight,
                                              backingScale: screen?.backingScaleFactor ?? 2) else {
            fatal("キャラの絵（シート）を読めません。8列×9行か11行、1536×1872・1536×2288 かその 2 倍の WebP が必要です。\n\(sheetURL?.path ?? "（.app の中に sheet.webp がありません）")")
        }
        let size = CGSize(width: (petHeight * 192 / 208).rounded(), height: petHeight)
        panel = PetPanel(size: size)
        view = PetView(frame: CGRect(origin: .zero, size: size))
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 30               // 電池のため。演出が物足りなければ 60
        scene = PetScene(sheet: sheet, size: size)
        view.presentScene(scene)
        view.onClick = { [weak self] in self?.scene.play(.waving, loops: 2); self?.say("click") }
        view.onDragStart = { [weak self] in self?.perch.cancelFlight(); self?.stopStroll(); self?.scene.play(.jumping) }
        view.onDragEnd = { [weak self] in
            guard let self else { return }
            self.clampToScreen(); self.perch.afterDrop(); self.savePosition()
            self.scene.play(.jumping, loops: 1); self.say("drag")
        }
        view.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        panel.contentView = view
        restorePosition(default: screen)
        panel.orderFrontRegardless()

        // 透明な所はクリックを下のアプリへ通す。強い権限は不要（マウス位置を読むだけ）
        hitTimer = every(1 / 30) { [weak self] in
            guard let self, let p = self.panel else { return }
            self.bubble.follow(p.frame)
            self.gazeTick()
            // 押している間は切り替えない（途中で通すと mouseUp が届かず、つかんだままになる）
            if self.view.dragging || NSEvent.pressedMouseButtons & 1 != 0 { return }
            let m = NSEvent.mouseLocation
            let local = CGPoint(x: m.x - p.frame.minX, y: m.y - p.frame.minY)
            let inside = p.frame.contains(m) && self.scene.hits(local)
            if p.ignoresMouseEvents == inside { p.ignoresMouseEvents = !inside }
        }
        idleTimer = every(12) { [weak self] in self?.stroll() }   // ときどき歩く

        // ときどき話しかける（8〜15 分おき）。確認用に DESKPET_CHAT_SEC で間隔を縮められる
        let test = ProcessInfo.processInfo.environment["DESKPET_CHAT_SEC"].flatMap(Double.init).map { max(1, $0) }
        let gap: () -> TimeInterval = { test ?? .random(in: 480...900) }
        nextChat = Date().addingTimeInterval(gap())
        chatTimer = every(min(test ?? 30, 30)) { [weak self] in
            guard let self, self.chatty, !self.view.dragging, Date() >= self.nextChat else { return }
            self.nextChat = Date().addingTimeInterval(gap())
            self.say(Lines.partOfDay(), "idle")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.say("hello_" + Lines.partOfDay())
        }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "キャラ")
        item.menu = makeMenu()

        signals.start(); pomodoro.start(); macWatch.start(); memos.start()
        if ProcessInfo.processInfo.environment["DESKPET_TEST_MENU"] == "1" { startTestHook() }
    }

    // MARK: 確認用（DESKPET_TEST_MENU=1 で起動したときだけ）。メニュー項目を名前の頭で押す・会話を送る
    func startTestHook() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(testHook(_:)),
            name: Notification.Name("jp.ryo.deskpet.test"), object: nil, suspensionBehavior: .deliverImmediately)
    }
    @objc func testHook(_ n: Notification) {
        guard let cmd = n.userInfo?["item"] as? String else { return }
        if cmd.hasPrefix("chat:") { chat.send(String(cmd.dropFirst(5))); return }
        if cmd == "perch-dump" {
            let vf = panel.screen?.visibleFrame ?? .zero
            var out = "test: pet \(panel.frame) visible \(vf)\n"
            for w in perch.windows() { out += "  \(w.id) \(w.frame) span \(String(describing: w.span))\n" }
            FileHandle.standardError.write(Data(out.utf8)); return
        }
        if cmd == "perch-jump" {
            FileHandle.standardError.write(Data("test: perch-jump \(perch.tryJump())\n".utf8)); return
        }
        func find(_ m: NSMenu) -> NSMenuItem? {
            for it in m.items {
                if it.title.hasPrefix(cmd), it.action != nil { return it }
                if let sub = it.submenu, let hit = find(sub) { return hit }
            }
            return nil
        }
        let menu = makeMenu()
        guard let it = find(menu), let action = it.action else {
            FileHandle.standardError.write(Data(("test: 見つからない \(cmd) / " + menu.items.map(\.title).joined(separator: " | ") + "\n").utf8)); return
        }
        FileHandle.standardError.write(Data("test: \(it.title)\n".utf8))
        NSApp.sendAction(action, to: it.target, from: it)
    }

    func applicationWillTerminate(_ n: Notification) { if panel != nil { savePosition() } }

    func fatal(_ message: String) -> Never {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
        if inBundle {                                      // .app から起動したときは画面で知らせる
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert(); a.messageText = "deskpet を起動できません"; a.informativeText = message; a.runModal()
        }
        exit(1)
    }

    /// 台詞を出す。おしゃべりを切っていても、クリックなど本人が触ったときの返事は出す
    func say(_ keys: String...) {
        let touched = keys.contains("click") || keys.contains("drag")
        guard chatty || touched, let text = lines.pick(keys) else { return }
        bubble.say(text, near: panel.frame)
    }

    /// 機能からの知らせ。おしゃべりの設定に関係なく出す（本人が機能を入れたときだけ呼ばれる）
    /// lock: 出している間はほかの吹き出しで上書きさせない（メモの知らせ用）
    func speak(_ text: String, hold: TimeInterval? = nil, lock: Bool = false) {
        guard !text.isEmpty, panel != nil else { return }
        bubble.say(text, near: panel.frame, hold: hold, lock: lock)
    }

    /// lines.json の key から 1 つ。無ければ fallback
    func line(_ key: String, _ fallback: String) -> String { lines.pick([key]) ?? fallback }

    /// 戻り先の動きを決め直す。考え中 > 確認待ち > 作業中（Claude Code・見張り・ポモドーロ） > ふだん
    func updateRest() {
        guard scene != nil else { return }
        let r: Motion = chat.busy ? .review
            : signals.hasWaiting ? .waiting
            : (signals.hasWork || pomodoro.isFocus) ? .work : .idle
        scene.setRest(r)
    }

    // MARK: 視線（マウスの方を見る）。11 行シートは視線の絵、9 行シートは体を少しかたむける
    func gazeTick() {
        guard let p = panel, let scene else { return }
        let m = NSEvent.mouseLocation
        let head = CGPoint(x: p.frame.midX, y: p.frame.minY + p.frame.height * 0.72)
        let dx = m.x - head.x, dy = m.y - head.y, dist = hypot(dx, dy)
        let active = gazeOn && scene.motion == .idle && !view.dragging && !perch.inFlight
        let near = active && dist < 520 && dist > 30
        if scene.sheet.rows >= 11 {
            // 真上を 0 として時計回りに 16 方向
            let a = atan2(dx, dy)                               // 真上から時計回りの角度（-π〜π）
            scene.gaze = near ? (Int((a / (2 * .pi) * 16).rounded()) + 16) % 16 : nil
        } else {
            let target: CGFloat = near ? -max(-1, min(1, dx / 300)) * 0.07 : 0   // 最大 4 度ほど
            let cur = scene.body.zRotation
            if abs(target - cur) > 0.0005 { scene.body.zRotation = cur + (target - cur) * 0.18 }
        }
        // 遠くから近づいてきたら、気づいて小さく弾む
        if dist > 400 { gazeFar = true }
        if near, dist < 140, gazeFar, Date() >= gazeNoticeAt {
            gazeFar = false; gazeNoticeAt = Date().addingTimeInterval(45); scene.squash(0.05)
        }
    }

    /// メニューを開いている間（.eventTracking）も止まらないよう .common に載せる
    func every(_ sec: TimeInterval, _ f: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: sec, repeats: true) { _ in f() }
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    // MARK: メニュー（開くたびに作り直して、チェックの状態を最新にする）
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        fill(menu)
        return menu
    }
    func menuNeedsUpdate(_ menu: NSMenu) { menu.removeAllItems(); fill(menu) }

    func fill(_ menu: NSMenu) {
        menu.addItem(withTitle: "手を振って", action: #selector(wave), keyEquivalent: "").target = self
        menu.addItem(withTitle: "何か話して", action: #selector(talk), keyEquivalent: "").target = self
        menu.addItem(withTitle: "話しかける…", action: #selector(openChat), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: pomodoro.menuTitle, action: #selector(togglePomodoro), keyEquivalent: "").target = self
        menu.addItem(withTitle: "メモを預ける…", action: #selector(askMemo), keyEquivalent: "").target = self
        memos.fillMenu(menu)
        menu.addItem(.separator())
        let chatItem = menu.addItem(withTitle: "ときどき話しかける", action: #selector(toggleChat), keyEquivalent: "")
        chatItem.target = self; chatItem.state = chatty ? .on : .off
        let toggles: [(String, Bool, Selector)] = [
            ("マウスを目で追う", gazeOn, #selector(toggleGaze)),
            ("窓の上に乗る", perch.enabled, #selector(togglePerch)),
            ("Mac の調子を見る", macWatch.enabled, #selector(toggleMacWatch)),
            ("Claude Code・見張りの知らせ", signals.enabled, #selector(toggleSignals)),
        ]
        for (title, on, sel) in toggles {
            let it = menu.addItem(withTitle: title, action: sel, keyEquivalent: ""); it.target = self; it.state = on ? .on : .off
        }
        for text in [macWatch.statusLine, signals.statusText()].compactMap({ $0 }) where !text.isEmpty {
            menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false
        }
        menu.addItem(withTitle: "会話の設定…", action: #selector(chatSettings), keyEquivalent: "").target = self
        let login = menu.addItem(withTitle: "ログイン時に起動", action: installed ? #selector(toggleLogin) : nil, keyEquivalent: "")
        login.target = self
        switch inBundle ? SMAppService.mainApp.status : .notRegistered {
        case .enabled: login.state = .on
        case .requiresApproval: login.state = .mixed; login.toolTip = "システム設定の「ログイン項目」で許可してください"
        default: login.state = .off
        }
        if !installed { login.toolTip = "./build.sh install で入れた deskpet.app から起動したときだけ使えます" }
        menu.addItem(.separator())
        menu.addItem(withTitle: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    @objc func wave() { scene.play(.waving, loops: 2); say("click") }
    @objc func talk() { bubble.say(lines.pick([Lines.partOfDay(), "idle"]) ?? "……", near: panel.frame) }
    @objc func toggleChat() { chatty.toggle(); if !chatty { bubble.hide() } }
    @objc func openChat() { chat.open() }
    @objc func chatSettings() { chat.settings() }
    @objc func togglePomodoro() { if pomodoro.running { pomodoro.stop() } else { pomodoro.begin() } }
    @objc func askMemo() { memos.ask() }
    @objc func toggleGaze() { gazeOn.toggle(); if !gazeOn { scene.gaze = nil; scene.body.zRotation = 0 } }
    @objc func togglePerch() { perch.enabled.toggle() }
    @objc func toggleMacWatch() { macWatch.enabled.toggle() }
    @objc func toggleSignals() { signals.enabled.toggle(); updateRest() }

    @objc func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled || svc.status == .requiresApproval {
                try svc.unregister()
            } else {
                try svc.register()
                if svc.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = "ログイン時の起動を切り替えられませんでした"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }

    // MARK: 位置（前回の場所に戻す。画面構成が変わって外に出るなら右下）
    func savePosition() {
        defaults.set([panel.frame.minX, panel.frame.minY], forKey: "position")
    }
    func restorePosition(default screen: NSScreen?) {
        if let p = defaults.array(forKey: "position") as? [Double], p.count == 2 {
            let f = CGRect(x: p[0], y: p[1], width: panel.frame.width, height: panel.frame.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(f) }) {
                panel.setFrameOrigin(f.origin); return
            }
        }
        if let s = screen?.visibleFrame { panel.setFrameOrigin(CGPoint(x: s.maxX - 260, y: s.minY)) }
    }

    func clampToScreen() {
        guard let s = (panel.screen ?? NSScreen.screens.first)?.visibleFrame else { return }
        let f = panel.frame
        panel.setFrameOrigin(CGPoint(x: min(max(f.minX, s.minX), s.maxX - f.width),
                                     y: min(max(f.minY, s.minY), s.maxY - f.height)))
    }

    func stopStroll() {
        strollTimer?.invalidate(); strollTimer = nil
        if scene.motion.walking { scene.play(scene.rest) }
        savePosition()
    }

    func stroll() {
        // 作業中（rest が idle 以外）は席を離れない
        guard strollTimer == nil, !view.dragging, !perch.inFlight, scene.motion == .idle, scene.rest == .idle,
              let s = panel.screen?.visibleFrame else { return }
        if perch.strollTurn() { return }                  // 窓に飛び乗る・飛び降りる番だった
        let range = perch.strollRange(default: s.minX...(s.maxX - panel.frame.width))
        let start = panel.frame.minX
        let x = min(max(start + .random(in: -220...220), range.lowerBound), range.upperBound)
        let dist = abs(x - start)
        guard dist > 30 else { return }
        scene.play(x > start ? .right : .left)
        let t0 = Date(), dur = dist / 90                 // 秒速 90pt
        strollTimer = every(1 / 30) { [weak self] in
            guard let self else { return }
            // 歩いている途中でクリックなどで別の動きになったら、そこで止まる
            guard self.scene.motion.walking else { self.stopStroll(); return }
            let k = min(1, Date().timeIntervalSince(t0) / dur)
            self.panel.setFrameOrigin(CGPoint(x: start + (x - start) * k, y: self.panel.frame.minY))
            if k >= 1 { self.stopStroll() }
        }
    }
}

// 合図を送るだけの呼び出し（--signal・--hook・--run など）は、アプリを起動せずにここで終わる
if let code = CLI.run(Array(CommandLine.arguments.dropFirst())) { exit(code) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)                // Dock に出さない（LSUIElement と同じ）
let delegate = App()
app.delegate = delegate
app.run()
