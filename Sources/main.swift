// デスクトップキャラの試作（Swift + SpriteKit・1ファイル）
// 使い方: swiftc -O main.swift -o deskpet && ./deskpet <spritesheet.webp>
// シートは 8 列 × 9 行か 11 行（1 コマ 192×208 またはその 2 倍）。ChatGPT Pets / TONARI と同じ並び
import AppKit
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
    func play(_ m: Motion, loops: Int = 0, then: Motion = .idle) {
        let changed = m != motion
        motion = m
        body.removeAction(forKey: "anim")
        let steps = m.frames.enumerated().flatMap { (c, d) -> [SKAction] in
            [.run { [weak self] in
                guard let self else { return }
                self.col = c
                self.body.texture = self.sheet.frames[m.row][c]
             }, .wait(forDuration: d)]
        }
        let once = SKAction.sequence(steps)
        if loops > 0 {
            body.run(.sequence([.repeat(once, count: loops), .run { [weak self] in self?.play(then) }]), withKey: "anim")
        } else {
            body.run(.repeatForever(once), withKey: "anim")
        }
        if changed { squash() }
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
        sheet.opaque(row: motion.row, col: col, u: p.x / size.width, v: 1 - p.y / size.height)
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
final class App: NSObject, NSApplicationDelegate {
    var panel: PetPanel!
    var view: PetView!
    var scene: PetScene!
    var hitTimer: Timer?
    var idleTimer: Timer?
    var strollTimer: Timer?
    var item: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        let path = CommandLine.arguments.dropFirst().first ?? "spritesheet.webp"
        // NSScreen.main は「いまキーボードがある画面」。メニューバーのある画面（screens.first）に出す
        let screen = NSScreen.screens.first
        guard let sheet = Sheet(url: URL(fileURLWithPath: path), pointHeight: petHeight,
                                backingScale: screen?.backingScaleFactor ?? 2) else {
            FileHandle.standardError.write("シートを読めません（8列×9行か11行、1536×1872・1536×2288 かその 2 倍）: \(path)\n".data(using: .utf8)!); exit(1)
        }
        let size = CGSize(width: (petHeight * 192 / 208).rounded(), height: petHeight)
        panel = PetPanel(size: size)
        view = PetView(frame: CGRect(origin: .zero, size: size))
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 30               // 電池のため。演出が物足りなければ 60
        scene = PetScene(sheet: sheet, size: size)
        view.presentScene(scene)
        view.onClick = { [weak self] in self?.scene.play(.waving, loops: 2) }
        view.onDragStart = { [weak self] in self?.stopStroll(); self?.scene.play(.jumping) }
        view.onDragEnd = { [weak self] in self?.clampToScreen(); self?.scene.play(.jumping, loops: 1) }
        view.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        panel.contentView = view
        if let s = screen?.visibleFrame { panel.setFrameOrigin(CGPoint(x: s.maxX - 260, y: s.minY)) }
        panel.orderFrontRegardless()

        // 透明な所はクリックを下のアプリへ通す。強い権限は不要（マウス位置を読むだけ）
        hitTimer = every(1 / 30) { [weak self] in
            guard let self, let p = self.panel else { return }
            // 押している間は切り替えない（途中で通すと mouseUp が届かず、つかんだままになる）
            if self.view.dragging || NSEvent.pressedMouseButtons & 1 != 0 { return }
            let m = NSEvent.mouseLocation
            let local = CGPoint(x: m.x - p.frame.minX, y: m.y - p.frame.minY)
            let inside = p.frame.contains(m) && self.scene.hits(local)
            if p.ignoresMouseEvents == inside { p.ignoresMouseEvents = !inside }
        }
        idleTimer = every(12) { [weak self] in self?.stroll() }   // ときどき歩く

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "キャラ")
        item.menu = makeMenu()
    }

    /// メニューを開いている間（.eventTracking）も止まらないよう .common に載せる
    func every(_ sec: TimeInterval, _ f: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: sec, repeats: true) { _ in f() }
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "手を振って", action: #selector(wave), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }
    @objc func wave() { scene.play(.waving, loops: 2) }

    func clampToScreen() {
        guard let s = (panel.screen ?? NSScreen.screens.first)?.visibleFrame else { return }
        let f = panel.frame
        panel.setFrameOrigin(CGPoint(x: min(max(f.minX, s.minX), s.maxX - f.width),
                                     y: min(max(f.minY, s.minY), s.maxY - f.height)))
    }

    func stopStroll() {
        strollTimer?.invalidate(); strollTimer = nil
        if scene.motion.walking { scene.play(.idle) }
    }

    func stroll() {
        guard strollTimer == nil, !view.dragging, scene.motion == .idle,
              let s = panel.screen?.visibleFrame else { return }
        let start = panel.frame.minX
        let x = min(max(start + .random(in: -220...220), s.minX), s.maxX - panel.frame.width)
        let dist = abs(x - start)
        guard dist > 30 else { return }
        scene.play(x > start ? .right : .left)
        let t0 = Date(), dur = dist / 90                 // 秒速 90pt
        strollTimer = every(1 / 30) { [weak self] in
            guard let self else { return }
            // 歩いている途中でクリックなどで別の動きになったら、そこで止まる
            guard self.scene.motion.walking else { self.strollTimer?.invalidate(); self.strollTimer = nil; return }
            let k = min(1, Date().timeIntervalSince(t0) / dur)
            self.panel.setFrameOrigin(CGPoint(x: start + (x - start) * k, y: self.panel.frame.minY))
            if k >= 1 { self.stopStroll() }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)                // Dock に出さない（LSUIElement と同じ）
let delegate = App()
app.delegate = delegate
app.run()
