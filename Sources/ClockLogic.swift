// クロックアクション：キャラの上で右ボタンを押したまま 8 方向のどれかへ動かして離すと、割り当てた操作が走る（JWCAD のクロックメニュー）。
// このファイルは画面を持たない部分：方向の計算・ジェスチャの流れ・キーの書き方と制限・一覧（clock.json）の読み書き。
// 画面（ダイヤルの小窓・右ボタンの受け口・実行）は Clock.swift、設定ページは StudioClock.swift。
import Foundation
import CoreGraphics
import AppKit
import ApplicationServices
import Carbon

// PURE-BEGIN 純粋な部分（方向・ジェスチャ・キー・一覧）
/// キー操作で送れる組み合わせ。「⌘⌃⌥ のどれかを含む」か「矢印・F キーなどの操作キー」だけ（文字そのものは送れない）
struct ClockChord: Equatable {
    var code: UInt16
    var cmd = false, ctrl = false, opt = false, shift = false
    var key: String                                   // 正規のキー名（"c"・"left"・"f5"）
    /// 正規の書き方（ctrl・opt・shift・cmd の順）
    var canonical: String { (ctrl ? "ctrl+" : "") + (opt ? "opt+" : "") + (shift ? "shift+" : "") + (cmd ? "cmd+" : "") + key }
    /// 画面に出す書き方（⌃⌥⇧⌘ の順の記号とキー）
    var display: String { (ctrl ? "⌃" : "") + (opt ? "⌥" : "") + (shift ? "⇧" : "") + (cmd ? "⌘" : "") + ClockKey.glyph(key) }
    /// macOS のイベントに付ける修飾キーの印（CGEventFlags と同じ値）
    var flagsRaw: UInt64 {
        (cmd ? CGEventFlags.maskCommand.rawValue : 0) | (ctrl ? CGEventFlags.maskControl.rawValue : 0)
            | (opt ? CGEventFlags.maskAlternate.rawValue : 0) | (shift ? CGEventFlags.maskShift.rawValue : 0)
    }
}

enum ClockKeyError: Error, Equatable {
    case syntax            // 書き方が読めない（知らないキー・二重・キーが無い・長すぎる）
    case needsModifier            // Return・Tab・Delete に ⌘⌃⌥ が無い（単独や Shift だけでは送らない）
    case needsCommandOrControl    // 英字・数字・Space に ⌘ も ⌃ も無い（⌥ や Shift だけだと、記号や大文字が入力されてしまう）
}

enum ClockKey {
    /// キーの種類。printable＝英字・数字・Space（⌘ か ⌃ が要る）／editing＝Return・Tab・Delete（⌘⌃⌥ のどれかが要る）／plain＝矢印・Home/End・PageUp/Down・Esc・F キー（単独でもよい）
    private enum Kind { case printable, editing, plain }
    private static let table: [String: (code: UInt16, kind: Kind)] = {
        var t: [String: (code: UInt16, kind: Kind)] = [:]
        let letters: [(String, UInt16)] = [("a", 0), ("s", 1), ("d", 2), ("f", 3), ("h", 4), ("g", 5), ("z", 6), ("x", 7), ("c", 8), ("v", 9), ("b", 11), ("q", 12), ("w", 13),
                                           ("e", 14), ("r", 15), ("y", 16), ("t", 17), ("o", 31), ("u", 32), ("i", 34), ("p", 35), ("l", 37), ("j", 38), ("k", 40), ("n", 45), ("m", 46)]
        let digits: [(String, UInt16)] = [("1", 18), ("2", 19), ("3", 20), ("4", 21), ("6", 22), ("5", 23), ("9", 25), ("7", 26), ("8", 28), ("0", 29)]
        for (k, c) in letters + digits { t[k] = (c, .printable) }
        t["space"] = (49, .printable)
        for (k, c) in [("return", 36), ("tab", 48), ("delete", 51), ("forwarddelete", 117)] as [(String, UInt16)] { t[k] = (c, .editing) }
        for (k, c) in [("esc", 53), ("left", 123), ("right", 124), ("down", 125), ("up", 126), ("home", 115), ("end", 119), ("pageup", 116), ("pagedown", 121)] as [(String, UInt16)] { t[k] = (c, .plain) }
        let fkeys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]     // F1〜F20
        for (i, c) in fkeys.enumerated() { t["f\(i + 1)"] = (c, .plain) }
        return t
    }()
    private static let alias: [String: String] = ["escape": "esc", "backspace": "delete", "del": "delete", "fdelete": "forwarddelete", "pgup": "pageup", "pgdn": "pagedown", "pgdown": "pagedown"]
    static let maxLength = 64

    /// "cmd+c" のような書き方を読む。大文字小文字・前後の空白・別名（command・control・option・alt）・並び順は問わない
    static func analyze(_ s: String) -> Result<ClockChord, ClockKeyError> {
        guard s.count <= maxLength else { return .failure(.syntax) }
        let parts = s.split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty }) else { return .failure(.syntax) }
        var cmd = false, ctrl = false, opt = false, shift = false
        var key: String?
        for p in parts {
            switch p {
            case "cmd", "command": guard !cmd else { return .failure(.syntax) }; cmd = true
            case "ctrl", "control": guard !ctrl else { return .failure(.syntax) }; ctrl = true
            case "opt", "option", "alt": guard !opt else { return .failure(.syntax) }; opt = true
            case "shift": guard !shift else { return .failure(.syntax) }; shift = true
            default:
                let name = alias[p] ?? p
                guard key == nil, table[name] != nil else { return .failure(.syntax) }
                key = name
            }
        }
        guard let key, let info = table[key] else { return .failure(.syntax) }
        switch info.kind {
        case .plain: break
        case .editing: if !(cmd || ctrl || opt) { return .failure(.needsModifier) }
        case .printable: if !(cmd || ctrl) { return .failure(.needsCommandOrControl) }
        }
        return .success(ClockChord(code: info.code, cmd: cmd, ctrl: ctrl, opt: opt, shift: shift, key: key))
    }
    static func parse(_ s: String) -> ClockChord? { if case .success(let c) = analyze(s) { return c }; return nil }

    static func glyph(_ key: String) -> String {
        switch key {
        case "left": return "←"; case "right": return "→"; case "up": return "↑"; case "down": return "↓"
        case "esc": return "⎋"; case "return": return "↩"; case "delete": return "⌫"; case "forwarddelete": return "⌦"; case "tab": return "⇥"
        case "space": return "Space"; case "home": return "Home"; case "end": return "End"; case "pageup": return "PageUp"; case "pagedown": return "PageDown"
        default: return key.uppercased()
        }
    }
}

/// 右ボタンを押してから離すまでの流れ（画面に依存しない）。座標は画面座標（右が +x、上が +y）
struct ClockGesture: Equatable {
    enum Phase: Equatable { case idle, pressed, dial }
    enum Out: Equatable {
        case none
        case showDial          // 10 動いた：ダイヤルを出す（向きは dir を見る）
        case dir(Int?)         // 向きが変わった（nil は中央の円の中）
        case fire(Int)         // 離した：その方向を実行
        case menu              // ほとんど動かさずに離した：右クリックのメニュー
        case cancel            // 動かしたが、円の中で離した・離す合図が届かなかった：何もしない
    }
    private(set) var phase = Phase.idle
    private(set) var origin = CGPoint.zero
    private(set) var dir: Int?

    private func sector(_ p: CGPoint) -> Int? { ClockLogic.sector(dx: p.x - origin.x, dy: p.y - origin.y) }
    private func far(_ p: CGPoint) -> CGFloat { hypot(p.x - origin.x, p.y - origin.y) }

    mutating func down(_ p: CGPoint) { phase = .pressed; origin = p; dir = nil }

    mutating func move(_ p: CGPoint) -> Out {
        switch phase {
        case .idle: return .none
        case .pressed:
            guard far(p) >= ClockLogic.moveStart else { return .none }     // 手ぶれはクリックのまま
            phase = .dial; dir = sector(p); return .showDial
        case .dial:
            let d = sector(p)
            guard d != dir else { return .none }
            dir = d; return .dir(d)
        }
    }

    /// 離した位置で最後に決める（動きの知らせが届いていなくても、離した位置を見る）
    mutating func up(_ p: CGPoint) -> Out {
        let was = phase
        phase = .idle; dir = nil
        switch was {
        case .idle: return .none
        case .pressed where far(p) < ClockLogic.moveStart: return .menu
        default:
            if let d = ClockLogic.sector(dx: p.x - origin.x, dy: p.y - origin.y) { return .fire(d) }
            return .cancel
        }
    }

    /// 離す合図が届かなかった（ほかの窓に取られた）ときに、押している扱いを解く。実行もメニューもしない
    mutating func abort() -> Out { let was = phase; phase = .idle; dir = nil; return was == .idle ? .none : .cancel }
}

/// トラックパッドの 2 本指移動（scrollWheel）をクロックアクションの仮想ポインタへ変換する純粋ロジック
enum ClockTrackpad {
    static let gain: CGFloat = 1.4              // 軽い 2 本指スライドでダイヤルが開いて方向を選べる感度
    static let maxRadius: CGFloat = 180         // 仮想ポインタが中心から離れすぎない上限

    /// スクロール増分 → 指の物理移動方向（右が +x、上が +y）。ナチュラルスクロール ON/OFF および上下反転設定に対応
    static func fingerDelta(deltaX: CGFloat, deltaY: CGFloat, inverted: Bool, invertY: Bool = false) -> CGVector {
        guard deltaX.isFinite, deltaY.isFinite else { return .zero }
        let s: CGFloat = inverted ? 1 : -1
        let ySign: CGFloat = invertY ? -1 : 1
        return CGVector(dx: deltaX * s * gain, dy: -deltaY * s * ySign * gain)
    }

    /// 累積ベクトルへ加算し、maxRadius 以内に収める
    static func accumulate(_ cur: CGVector, add: CGVector) -> CGVector {
        let nx = cur.dx + add.dx, ny = cur.dy + add.dy
        let r = hypot(nx, ny)
        guard r.isFinite else { return cur }
        guard r > maxRadius, r > 0 else { return CGVector(dx: nx, dy: ny) }
        let k = maxRadius / r
        return CGVector(dx: nx * k, dy: ny * k)
    }
}

enum ClockLogic {
    static let dirIDs = ["up", "upRight", "right", "downRight", "down", "downLeft", "left", "upLeft"]     // 真上から時計回り
    static let dirNames = ["上", "右上", "右", "右下", "下", "左下", "左", "左上"]
    static let kinds = ["app", "folder", "url", "script", "key", "deskpet"]
    static let deskpetActions: [(id: String, name: String, detail: String)] = [
        ("chat", "AIと話す", "AI に話しかける"),
        ("keep-clipboard", "キープに追加", "クリップボードをキープに追加"),
        ("keep-paste", "キープを貼る", "最新のキープをコピー／貼り付け"),
        ("pomodoro", "ポモドーロ", "ポモドーロ開始／停止"),
        ("memo", "メモを預ける", "メモを預ける"),
        ("hide", "しばらく隠れる", "30分隠れる"),
        ("ai-clipboard", "AIに送る", "クリップボードの文章を AI に送る"),
        ("ai-polish", "選択文を校正", "選択中の文章を AI で校正して差し替え候補を出す"),
        ("ai-translate", "選択文を翻訳", "選択中の文章を AI で翻訳して差し替え候補を出す"),
        ("ocr-clipboard", "画像からOCR", "クリップボードの画像から文字を読み取ってコピー"),
        ("pocket", "ポケット開閉", "一時ファイル預かりポケットを表示／隠す"),
        ("settings", "設定を開く", "Sobapal の設定画面を開く"),
        ("meltype-quick-add", "語句登録", "Meltype のクイック語句登録をすぐ開く"),
        ("meltype-dict", "Meltype辞書", "Meltype 辞書・設定画面を開く"),
        ("meltype-judge", "判定を調べる", "選択語・直前語を Meltype の「判定を調べる」で開く"),
        ("meltype-reconvert", "再変換", "選択中の文字を Meltype で再変換する"),
        ("meltype-toggle-live", "ライブ変換切替", "Meltype のライブ変換 ON/OFF を切り替える"),
        ("meltype-toggle-zenzai", "Zenzai切替", "Meltype の Zenzai ニューラル変換 ON/OFF を切り替える"),
        ("meltype-level-cycle", "判定強さ切替", "Meltype の日英自動判定の強さを順に切り替える"),
        ("meltype-learn-en", "英字で学習", "選択語・直前語を Meltype に「英字のまま」として覚えさせる"),
        ("meltype-learn-jp", "かなで学習", "選択語・直前語を Meltype に「かなにする」として覚えさせる"),
        ("meltype-domains", "専門用語集", "Meltype の専門用語集タブを開く"),
    ]
    static let deskpetActionIDs: [String] = deskpetActions.map { $0.id }
    static func deskpetActionTitle(_ id: String) -> String { deskpetActions.first { $0.id == id }?.name ?? "" }
    static func deskpetActionDetail(_ id: String) -> String { deskpetActions.first { $0.id == id }?.detail ?? "" }
    static let moveStart: CGFloat = 10          // これだけ動くまでは、ふつうの右クリック
    static let deadRadius: CGFloat = 26         // 中央の円（この中では方向なし＝取り消し）
    static let releaseGrace: TimeInterval = 0.3 // 右ボタンが離れたのを見てから、離す合図を待つ秒数（待っても来なければ、取りこぼし）
    static let ringRadius: CGFloat = 132        // ダイヤルの外の半径（画面のダイヤルと、設定ページのダイヤルの形をそろえる）
    static let nameLimit = 12                   // ダイヤルに収めるため、「よく使うもの」（30）より短い
    static let maxFileSize = 256_000            // 「よく使うもの」と同じ（8 件 × 2000 文字を、絵文字で書いても読み戻せる）

    static func kindTitle(_ kind: String) -> String {
        switch kind {
        case "app": return "アプリを開く"; case "folder": return "フォルダを開く"; case "url": return "ページを開く"
        case "script": return "コマンドを実行"; case "key": return "キー操作"; case "deskpet": return "Deskpet の操作"; default: return ""
        }
    }

    /// 向き（0=上 … 7=左上、時計回り）。真上を 0 度として 45 度ずつ、境目は 22.5 度。中央の円の中・数が読めないときは nil
    static func sector(dx: CGFloat, dy: CGFloat, dead: CGFloat = ClockLogic.deadRadius) -> Int? {
        guard dx.isFinite, dy.isFinite, hypot(dx, dy) >= dead else { return nil }       // 数が壊れて届いても、落ちずに「方向なし」
        var a = atan2(Double(dx), Double(dy))
        if a < 0 { a += 2 * .pi }
        return Int(((a + .pi / 8) / (.pi / 4)).rounded(.down)) % 8
    }

    /// 設定ページのダイヤルを、クリックした位置（左上が原点・下向きが +y の画面の座標）から、方向に直す。
    /// size はダイヤルの 1 辺。円の外・中央の円の中は nil。実際の画面のダイヤル（ringRadius・deadRadius）と同じ比
    static func dialPick(x: CGFloat, y: CGFloat, size: CGFloat) -> Int? {
        let r = size / 2
        guard hypot(x - r, y - r) <= r else { return nil }
        return sector(dx: x - r, dy: r - y, dead: r * deadRadius / ringRadius)
    }

    // MARK: 一覧の読み込み
    struct Loaded: Equatable {
        var slots: [LauncherEntry?] = Array(repeating: nil, count: 8)
        var appSlots: [String: [LauncherEntry?]] = [:]
        var invalid = 0          // 読めなかった（飛ばした）件数
        var unknown = 0          // 知らない方向の名前（飛ばした）件数
        var unreadable = false   // ファイル全体が読めない
    }

    /// 1 件ずつ読む。壊れた件は飛ばして数える（黙って消さない）。ファイルは書き換えない
    static func load(_ data: Data?) -> Loaded {
        guard let data else { return Loaded() }
        guard !data.isEmpty, data.count <= maxFileSize, let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return Loaded(unreadable: true) }
        var out = Loaded()
        for (key, value) in obj {
            if key == "apps" {
                guard let appsDict = value as? [String: Any] else { out.invalid += 1; continue }
                for (rawID, profileVal) in appsDict {
                    let bid = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !bid.isEmpty, let profileDict = profileVal as? [String: Any] else { out.invalid += 1; continue }
                    var slots: [LauncherEntry?] = Array(repeating: nil, count: dirIDs.count)
                    for (dirKey, entryVal) in profileDict {
                        guard let i = dirIDs.firstIndex(of: dirKey) else { out.unknown += 1; continue }
                        if let e = entry(from: entryVal) { slots[i] = e } else { out.invalid += 1 }
                    }
                    if slots.contains(where: { $0 != nil }) { out.appSlots[bid] = slots }
                }
                continue
            }
            guard let i = dirIDs.firstIndex(of: key) else { out.unknown += 1; continue }
            if let e = entry(from: value) { out.slots[i] = e } else { out.invalid += 1 }
        }
        return out
    }

    /// 前面アプリの bundleID に一致する方向だけ上書きし、未設定の方向は共通スロットを継承する
    static func resolveSlots(base: [LauncherEntry?], appSlots: [String: [LauncherEntry?]], bundleID: String?) -> [LauncherEntry?] {
        var result: [LauncherEntry?] = Array(repeating: nil, count: dirIDs.count)
        for i in 0..<min(base.count, dirIDs.count) { result[i] = base[i] }
        guard let bundleID, !bundleID.isEmpty, let overrides = appSlots[bundleID] else { return result }
        for i in 0..<min(overrides.count, dirIDs.count) {
            if let e = overrides[i] { result[i] = e }
        }
        return result
    }

    /// 検証して整えた 1 件（だめなら nil）。app・folder・url・script は「よく使うもの」と同じ検証。key はキーの書き方と制限。deskpet は内蔵アクション
    static func entry(from any: Any) -> LauncherEntry? {
        guard let d = any as? [String: Any], let k = d["kind"] as? String, kinds.contains(k),
              let n = d["name"] as? String, let t = d["target"] as? String else { return nil }
        let e: LauncherEntry?
        if k == "key" {
            let name = Lines.clean(n, limit: 10_000)
            let target = t.trimmingCharacters(in: .whitespaces)
            e = (!name.isEmpty && ClockKey.parse(target) != nil) ? LauncherEntry(name: name, kind: k, target: target) : nil
        } else if k == "deskpet" {
            let name = Lines.clean(n, limit: 10_000)
            let target = t.trimmingCharacters(in: .whitespaces)
            e = (!name.isEmpty && deskpetActionIDs.contains(target)) ? LauncherEntry(name: name, kind: k, target: target) : nil
        } else {
            e = LauncherLogic.entry(from: ["name": n, "kind": k, "target": t])
        }
        guard let e, e.name.count <= nameLimit else { return nil }     // 名前は長すぎたら切らずに断る
        return e
    }

    /// 方向の名前ごとに書き出す（空の方向は書かない）。日本語・スラッシュはそのまま読める形で、順番は決めてある
    static func encode(_ slots: [LauncherEntry?], appSlots: [String: [LauncherEntry?]] = [:]) -> Data {
        var obj: [String: Any] = [:]
        for (i, s) in slots.prefix(dirIDs.count).enumerated() { if let s { obj[dirIDs[i]] = ["name": s.name, "kind": s.kind, "target": s.target] } }
        var appsObj: [String: Any] = [:]
        for (bid, appSlotList) in appSlots where !bid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var sub: [String: Any] = [:]
            for (i, s) in appSlotList.prefix(dirIDs.count).enumerated() {
                if let s { sub[dirIDs[i]] = ["name": s.name, "kind": s.kind, "target": s.target] }
            }
            if !sub.isEmpty { appsObj[bid] = sub }
        }
        if !appsObj.isEmpty { obj["apps"] = appsObj }
        if obj.isEmpty { return Data("{}\n".utf8) }
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        return data + Data("\n".utf8)
    }

    /// 設定画面の入力が保存してよいものか。だめなら理由（一覧の検証と同じ判定を通すので、画面と読み込みで食い違わない）
    static func check(name: String, kind: String, target: String) -> (entry: LauncherEntry?, problem: String?) {
        let n = Lines.clean(name, limit: 10_000)
        if n.isEmpty { return (nil, "表示名を入れてください") }
        if n.count > nameLimit { return (nil, "表示名は \(nameLimit) 文字までです（いま \(n.count) 文字）") }
        guard kinds.contains(kind) else { return (nil, "種類を選んでください") }
        if let e = entry(from: ["name": n, "kind": kind, "target": target]) { return (e, nil) }
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case "key":
            switch ClockKey.analyze(t) {
            case .failure(.needsCommandOrControl): return (nil, "⌘（cmd）か ⌃（ctrl）を含めてください（英字・数字・Space は、⌥（opt）や Shift だけでは送れません。例：cmd+c）")
            case .failure(.needsModifier): return (nil, "⌘（cmd）・⌃（ctrl）・⌥（opt）のどれかを含めてください（Return・Tab・Delete は、単独や Shift だけでは送れません。例：cmd+return）")
            default: return (nil, "キーの書き方が読めません（例：cmd+c、shift+cmd+z、ctrl+left、f5）")
            }
        case "url": return (nil, "http:// か https:// で始まるページの住所を入れてください")
        case "app": return (nil, "アプリの場所（〜.app）を、/ か ~ から書いてください")
        case "folder": return (nil, "フォルダの場所を、/ か ~ から書いてください")
        case "deskpet": return (nil, "Deskpet の操作を選んでください")
        default:
            if t.isEmpty { return (nil, "実行するコマンドを入れてください") }
            if t.count > LauncherLogic.scriptLimit { return (nil, "コマンドは \(LauncherLogic.scriptLimit) 文字までです") }
            return (nil, "コマンドに使えない文字が入っています")
        }
    }

    /// メニューや設定画面に添える注意書き（読めなかった件数など）
    static func notices(_ l: Loaded) -> [String] {
        var out: [String] = []
        if l.unreadable { out.append("クロックアクションの一覧を読めませんでした（大きすぎるか、書き方がちがいます）。いま保存すると、元のファイルは別の名前で残します") }
        if l.invalid > 0 { out.append("読めなかった項目が \(l.invalid) 件あります（飛ばしています）") }
        if l.unknown > 0 { out.append("知らない方向の名前が \(l.unknown) 件あります（飛ばしています）") }
        return out
    }

    /// クロックから許可したコマンドの印（名前＋中身の SHA-256）を覚える設定の場所。「よく使うもの」の launcherApproved とは別にして、
    /// 互いに読まない・書かない（メニューで許可したコマンドは、クロックの一振りでは、初回にもう一度確認する。手の滑りでも発火するため）
    static let approvedKey = "clockApproved"

    /// お知らせ（許可・壊れた一覧）を出す間隔。この秒数を超えてから、また出す
    static let noticeInterval: TimeInterval = 600
    /// 前に出した時刻から、また出してよいか。時計を戻されて「前に出した時刻」が先になっていても、出せなくならない
    static func noticeDue(last: Date, now: Date) -> Bool { now < last || now.timeIntervalSince(last) > noticeInterval }
    /// 吹き出しを出せるか。邪魔しないモード中と、ほかの知らせ（予定・メモなど）が「上書き禁止」で出ている間は、出せない
    /// （出せないのに「出した」と数えると、10 分の枠だけ使い切って、一言が伝わらない）
    static func canNotice(quiet: Bool, locked: Bool) -> Bool { !quiet && !locked }

    /// 一覧が読めない・一部読めないときに、右ボタンを押した瞬間に吹き出しで出す一言（割り当てたのに動かないように見えるのを防ぐ）。無ければ nil
    static func brokenNotice(_ l: Loaded) -> String? {
        var parts: [String] = []
        if l.unreadable { parts.append("一覧（clock.json）を読めませんでした") }
        if l.invalid > 0 { parts.append("読めなかった項目が \(l.invalid) 件あります") }
        if l.unknown > 0 { parts.append("知らない方向の名前が \(l.unknown) 件あります") }
        guard !parts.isEmpty else { return nil }
        return "クロックアクション：" + parts.joined(separator: "。") + "。設定の「クロックアクション」で確かめられます。"
    }

    /// 危ない組み合わせへの注意（止めはしない。設定画面で気づけるようにする）
    static func danger(_ target: String) -> String? {
        guard let c = ClockKey.parse(target) else { return nil }
        // 組み合わせの形（キー・⌘・⌃・⌥・⇧）で決める。⇧ や ⌥ を足した同じ種類（⇧⌘W・⌥⌘Q・⌥⌘⌫ など）も拾う
        // （⌥⌘⌫ や ⌥⇧⌘⌫ の働きは、macOS の一般的な知識で、実機では未確認）
        switch (c.key, c.cmd, c.ctrl, c.opt, c.shift) {
        case ("q", true, true, _, _): return "画面をロックします"
        case ("q", true, _, _, true): return "ログアウトします"
        case ("q", true, _, _, _): return "アプリを終了します。保存していない内容は失われることがあります"
        case ("w", true, _, _, _): return "ウィンドウやタブを閉じます。保存していない内容は失われることがあります"
        case ("delete", true, _, true, true): return "ゴミ箱を、確認なしで空にします"
        case ("delete", true, _, _, true): return "ゴミ箱を空にする操作です"
        case ("delete", true, _, true, _): return "Finder では、選んだファイルを、ゴミ箱を通さずにすぐ削除します"
        case ("delete", true, _, _, _): return "Finder では選んだファイルをゴミ箱へ移します。文章を書くアプリでは 1 行を消すことがあります"
        case ("esc", true, _, true, _): return "アプリを強制終了する画面を開きます"
        case ("c", false, true, false, _): return "ターミナルでは、実行中の処理を中断します"
        case ("d", false, true, false, _): return "ターミナルでは、入力の終わりを送ります（ターミナルの中の画面が閉じることがあります）"
        case ("return", true, false, false, false): return "メールやチャットなどでは、送信になることがあります"
        default: return nil
        }
    }

    /// すぐ選べる組み合わせ（危ないものは入れない）
    static let keyPresets: [(name: String, chord: String)] = [
        ("コピー", "cmd+c"), ("貼り付け", "cmd+v"), ("切り取り", "cmd+x"), ("すべて選択", "cmd+a"), ("元に戻す", "cmd+z"),
        ("やり直し", "shift+cmd+z"), ("保存", "cmd+s"), ("検索", "cmd+f"), ("新規", "cmd+n"),
    ]

    /// 設定画面の「見本を入れる」：上=コピー、下=貼り付けを中心にした 8 個（時計回り）
    static let sample: [LauncherEntry?] = [
        LauncherEntry(name: "コピー", kind: "key", target: "cmd+c"),
        LauncherEntry(name: "切り取り", kind: "key", target: "cmd+x"),
        LauncherEntry(name: "すべて選択", kind: "key", target: "cmd+a"),
        LauncherEntry(name: "元に戻す", kind: "key", target: "cmd+z"),
        LauncherEntry(name: "貼り付け", kind: "key", target: "cmd+v"),
        LauncherEntry(name: "やり直し", kind: "key", target: "shift+cmd+z"),
        LauncherEntry(name: "計算機", kind: "app", target: "/System/Applications/Calculator.app"),
        LauncherEntry(name: "ダウンロード", kind: "folder", target: "~/Downloads"),
    ]

}

/// キー配列（いまの ASCII 入力の配列）。英字・数字を、その文字が出るキーの番号に直す。
/// キーの番号は「物理キーの位置」なので、QWERTY の番号のまま送ると、Dvorak・AZERTY などでは別のキー（⌘X が ⌘Q になるなど）になってしまう
enum ClockLayout {
    /// そのキー（番号）が、その配列で出す文字。修飾キーは ⌘ と ⌃ だけを見る（⌘ を押したときだけ並びを変える「Dvorak - QWERTY ⌘」のため。
    /// ⌃ の表は、⌃ を押したときに出す制御文字（⌃A〜⌃Z は 0x01〜0x1A）が入っている）。⌘ と ⌃ の両方のときは ⌘ の表。読めなければ nil
    static func character(code: UInt16, layoutData: Data, keyboardType: UInt32, command: Bool, control: Bool = false) -> String? {
        guard layoutData.count >= MemoryLayout<UCKeyboardLayout>.size else { return nil }
        return layoutData.withUnsafeBytes { raw -> String? in
            guard let p = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var dead: UInt32 = 0, len = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let mods: UInt32 = command ? UInt32(cmdKey >> 8) & 0xFF : (control ? UInt32(controlKey >> 8) & 0xFF : 0)
            let st = UCKeyTranslate(p, code, UInt16(kUCKeyActionDown), mods, keyboardType, OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &len, &chars)
            guard st == noErr, len > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: len)
        }
    }

    /// 英字 1 文字・数字 1 文字のキー（"c" など）を、その配列で出すキーの番号に直す。defaultCode（QWERTY の番号）がそのまま合うならそれを使う。
    /// 配列のどのキーにも無ければ nil（別のキーを送るくらいなら、送らない。たとえば AZERTY の数字は ⇧ が要るので見つからない）
    static func resolve(defaultCode: UInt16, key: String, command: Bool, layoutData: Data, keyboardType: UInt32) -> UInt16? {
        if character(code: defaultCode, layoutData: layoutData, keyboardType: keyboardType, command: command) == key { return defaultCode }
        for code in UInt16(0)...50 where code != defaultCode {
            if character(code: code, layoutData: layoutData, keyboardType: keyboardType, command: command) == key { return code }
        }
        return nil
    }

    /// 送るキーの番号。英字・数字（1 文字）は配列から引き、引けなければ nil＝送らない。
    /// 矢印・Space・Return・Esc・F キーなどは、どの配列でも同じ物理キーなので、表の番号のまま。
    /// currentLayoutData：いま前にいるアプリの入力の配列。ASCII の配列と違うとき（ロシア語などで使っているとき）は、
    /// その配列の ⌘ の表でも、同じ文字になることを確かめる。食い違えば、別のキーを送るおそれがあるので送らない（nil）
    /// 前にいる配列が取れないとき（currentLayoutData が nil）は、確かめを足さず、ASCII の配列だけで送る（取れる条件を実機で確かめていないので、
    /// 「送らない」にすると、⌘C まで使えなくなるおそれがある。確かめられなくなるだけで、R2-01 より前の動きに戻る）。引数は必須（渡し忘れを、コンパイルで気づけるように）
    static func sendCode(_ c: ClockChord, layoutData: () -> Data?, currentLayoutData: () -> Data?, keyboardType: UInt32) -> UInt16? {
        guard c.key.count == 1 else { return c.code }
        guard let data = layoutData(),
              let code = resolve(defaultCode: c.code, key: c.key, command: c.cmd, layoutData: data, keyboardType: keyboardType),
              confirms(code, c, in: data, keyboardType: keyboardType) else { return nil }
        if let cur = currentLayoutData(), cur != data {
            if controlLetter(c) != nil {
                // ⌃ だけの英字は、前にいる配列の ⌃ の表で確かめる。さらに、その配列の修飾なしの表で、別の英小文字になる番号も送らない
                // （どちらの表を読まれても、別の制御文字にならないように。ロシア語などで、英字でない文字になるのはかまわない）
                guard confirms(code, c, in: cur, keyboardType: keyboardType) else { return nil }
                if let plain = character(code: code, layoutData: cur, keyboardType: keyboardType, command: false),
                   plain != c.key, plain.unicodeScalars.count == 1, let u = plain.unicodeScalars.first, u.value >= 0x61, u.value <= 0x7A { return nil }
            } else {
                guard character(code: code, layoutData: cur, keyboardType: keyboardType, command: true) == c.key else { return nil }
            }
        }
        return code
    }

    /// ⌃ だけ（⌘ なし）の英字なら、その制御文字（⌃A〜⌃Z＝0x01〜0x1A）。それ以外は nil
    static func controlLetter(_ c: ClockChord) -> String? {
        guard c.ctrl, !c.cmd, c.key.count == 1, let u = c.key.unicodeScalars.first, u.value >= 0x61, u.value <= 0x7A else { return nil }
        return String(UnicodeScalar(u.value - 0x60)!)
    }

    /// 選んだ番号が、その配列でも、頼んだ文字になるか。⌃ だけの英字は、OS が ⌃ の表を読むかもしれないので、そこでも制御文字になることを確かめる
    /// （「Dvorak - QWERTY ⌘」など 15 ほどの配列では、⌃ の表の並びが、修飾なしの表と違う。違えば、別の制御文字（⌃C のつもりが ⌃I＝Tab など）を送るので、送らない）。
    /// それ以外（⌘ つき・⌃ と数字）は、そのまま通す（⌃ と数字には、決まった制御文字が無い）
    static func confirms(_ code: UInt16, _ c: ClockChord, in data: Data, keyboardType: UInt32) -> Bool {
        guard let cc = controlLetter(c) else { return true }
        return character(code: code, layoutData: data, keyboardType: keyboardType, command: false, control: true) == cc
    }

    /// 送るキーのイベント（押す・離す）を作る。送らずに作れるので、番号と修飾キーを試験で確かめられる。作れなければ nil＝送らない
    static func events(for c: ClockChord, layoutData: () -> Data?, currentLayoutData: () -> Data?, keyboardType: UInt32) -> (down: CGEvent, up: CGEvent)? {
        guard let code = sendCode(c, layoutData: layoutData, currentLayoutData: currentLayoutData, keyboardType: keyboardType),
              let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: false) else { return nil }
        let flags = CGEventFlags(rawValue: c.flagsRaw)
        down.flags = flags; up.flags = flags
        return (down, up)
    }

    /// いまの ASCII 入力の配列のデータ（かな入力のときも、⌘ のショートカットは、ASCII 入力の配列で決まる）。取れなければ nil
    static func currentLayoutData() -> Data? {
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        return Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
    }

    /// いま前にいるアプリが使っている入力の配列のデータ（IME のときは、その下の配列）。取れなければ nil
    static func frontLayoutData() -> Data? {
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        return Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
    }

    /// 作ったイベントを、押す→離すの順に post へ渡す（実際の送り先は ClockKeys.post）。作れなければ何も渡さず false
    static func send(_ c: ClockChord, layoutData: () -> Data?, currentLayoutData: () -> Data?, keyboardType: UInt32, post: (CGEvent) -> Void) -> Bool {
        guard let ev = events(for: c, layoutData: layoutData, currentLayoutData: currentLayoutData, keyboardType: keyboardType) else { return false }
        post(ev.down); post(ev.up)
        return true
    }
}

enum ClockStore {
    /// 一覧を読む（ファイルが無ければ空。大きすぎる・読めないものは「読めない扱い」で、ファイルには触れない）
    static func read(_ url: URL) -> ClockLogic.Loaded {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return ClockLogic.Loaded() }
        if let size = fileSize(url), size > ClockLogic.maxFileSize { return ClockLogic.Loaded(unreadable: true) }
        guard let data = try? Data(contentsOf: url) else { return ClockLogic.Loaded(unreadable: true) }
        return ClockLogic.load(data)
    }

    /// 保存する。元のファイルに読めなかった中身があれば、先にそれを別名（clock.broken-日時.json）で残す（残せなければ保存しない）。
    /// いつも直前の版を clock.json.bak にも残す。最後に、途中で止まっても半端なファイルにならない書き方で置き換える
    @discardableResult
    static func write(_ slots: [LauncherEntry?], appSlots: [String: [LauncherEntry?]]? = nil, to target: URL, now: Date = Date()) -> Bool {
        let url = realURL(target)             // シンボリックリンクなら、リンクごと置き換えず、リンク先に書く（.bak と退避も、リンクでなくふつうのファイルで作る）
        let fm = FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil { return false }      // 8 回たどっても、まだリンク（9 段以上・輪）：リンクを壊さない
        if fm.fileExists(atPath: url.path), !isRegularFile(url) { return false }                // 行き先がフォルダなど、ふつうのファイルでないなら、何もしない（フォルダごとの複製や、書き込みの失敗を起こさない）
        do { try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) } catch { return false }
        var preservedAppSlots = appSlots ?? [:]
        if fm.fileExists(atPath: url.path) {
            let old = read(url)
            if appSlots == nil, !old.unreadable { preservedAppSlots = old.appSlots }
            if old.unreadable || old.invalid > 0 || old.unknown > 0 {
                guard keepBroken(url, now: now) else { return false }
            }
            let bak = url.appendingPathExtension("bak")
            try? fm.removeItem(at: bak)
            if isRegularFile(url) { try? fm.copyItem(at: url, to: bak) }                        // コピーの直前にも、ふつうのファイルか見る
        }
        do { try ClockLogic.encode(slots, appSlots: preservedAppSlots).write(to: url, options: .atomic) } catch { return false }
        return true
    }

    /// シンボリックリンクをたどった先（先がまだ無くても、その場所）。たどるのは 8 回まで
    static func realURL(_ url: URL) -> URL {
        var u = url, hops = 0
        while hops < 8, let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: u.path) {
            // 相対リンクは、リンクのあるフォルダから数える。そのフォルダ自身がリンクのときは、本物の場所に直してから数える
            // （「..」を文字の上だけで片づけると、OS が指す先とちがう場所になる）
            u = URL(fileURLWithPath: dest, relativeTo: u.deletingLastPathComponent().resolvingSymlinksInPath()).standardizedFileURL
            hops += 1
        }
        return u
    }

    /// ふつうのファイルか（フォルダ・名前付きパイプなどは false）
    /// （同じ URL の値は、resourceValues の答えを使い回すので使わない。attributesOfItem は、呼ぶたびに調べる）
    static func isRegularFile(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeRegular
    }

    /// ファイルの大きさ（バイト）。呼ぶたびに調べる（同じ URL の値の使い回しを通らない）。調べられなければ nil
    static func fileSize(_ url: URL) -> Int? {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue
    }

    private static func keepBroken(_ url: URL, now: Date) -> Bool {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = f.string(from: now), dir = url.deletingLastPathComponent(), fm = FileManager.default
        guard isRegularFile(url) else { return false }                // コピーの直前にも、ふつうのファイルか見る（途中でフォルダに入れ替わっても、フォルダごと複製しない）
        for n in 1...99 {
            let dest = dir.appendingPathComponent("clock.broken-\(stamp)" + (n == 1 ? "" : "-\(n)") + ".json")
            if fm.fileExists(atPath: dest.path) { continue }           // 前の退避は上書きしない
            return (try? fm.copyItem(at: url, to: dest)) != nil
        }
        return false
    }
}
// PURE-END

/// 前面アプリの識別子（Clock.swift 側に bundleIdentifier を直接置かないための薄い口）
enum ClockApp {
    static func id(of app: NSRunningApplication?) -> String? { app?.bundleIdentifier }
}

/// キーを送る。macOS の「アクセシビリティ」の許可が要る。送るだけで、打ったキーや画面の中身は読まない
enum ClockKeys {
    static var trusted: Bool { AXIsProcessTrusted() }
    /// macOS の許可の案内を出す（システム設定の「アクセシビリティ」へ進める）
    static func prompt() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
    static func openSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }
    /// 1 つの組み合わせを送る（押す→離す）。送れなければ false
    @discardableResult
    static func post(_ c: ClockChord) -> Bool {
        // 英字・数字は、いまの配列でその文字が出るキーへ直して送る（QWERTY の番号のまま送ると、別の配列では別のキーになる）。直せなければ送らない。
        // 配列を取るところ（ClockLayout.currentLayoutData・frontLayoutData）と、作って、押す→離すの順に渡すところ（ClockLayout.send）は、試験で確かめる。
        // ここは、それらをつなぎ、実際の送り先（macOS）を渡すだけ
        ClockLayout.send(c, layoutData: ClockLayout.currentLayoutData, currentLayoutData: ClockLayout.frontLayoutData, keyboardType: UInt32(LMGetKbdType()), post: { $0.post(tap: .cghidEventTap) })
    }
}
