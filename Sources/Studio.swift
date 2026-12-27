// 設定画面（Studio）：キャラ絵を生かしたサイドバーと、グループ分けした設定。ライト/ダーク両対応の SwiftUI
// 親は App に `lazy var studio = Studio(app: self)` を足し、メニューなどから studio.show() を呼ぶ。
// 変更のたびに NotificationCenter へ "DeskpetPreferences" を送る（親が refreshAppearance する）。
import AppKit
import SwiftUI
import ServiceManagement

// PURE-BEGIN 純粋な部分（キー・既定値・範囲・リセット）
enum StudioPrefs {
    enum Kind { case bool(Bool), double(Double, ClosedRange<Double>), int(Int, ClosedRange<Int>), string(String) }
    /// 新規キーの正本（BRIEF の共通契約）。リセットはここにあるキーだけを消す
    static let specs: [(key: String, kind: Kind)] = [
        ("petScale", .double(1, 0.5...1.8)), ("petOpacity", .double(1, 0.25...1)),
        ("petPass", .bool(false)), ("petFade", .bool(false)), ("petDodge", .bool(false)),
        ("petEco", .bool(true)), ("petStill", .bool(false)), ("petTop", .bool(true)), ("petShareHide", .bool(false)),
        ("walkSpeed", .double(1, 0.5...2)), ("walkRate", .double(1, 0...2)), ("chatRate", .double(1, 0.25...2)),
        ("bubbleSeconds", .double(6, 3...20)), ("bubbleFont", .double(14, 12...22)),
        ("petName", .string("")), ("petMood", .int(0, 0...5)),
        ("workMinutes", .int(25, 1...90)), ("restMinutes", .int(5, 1...30)), ("petChime", .bool(false)),
        // LANE-SPECS: perf
        ("petEcoBattery", .bool(true)), ("petIdlePause", .bool(true)),
        ("withMeltype", .bool(false)),
        //
        // LANE-SPECS: guard
        ("quietCall", .bool(true)), ("awakeWhileWatching", .bool(true)), ("netNotice", .bool(true)), ("chargerNotice", .bool(true)), ("downloadNotice", .bool(false)),
        //
        // LANE-SPECS: assist
        ("weatherOn", .bool(false)), ("weatherPlace", .string("")),
        ("breakMinutes", .int(60, 30...120)), ("eyeBreak", .bool(false)),
        //
        // LANE-SPECS: bond
        ("keyCount", .bool(true)), ("typingQuiet", .bool(true)),   // 案 13
        //
        // LANE-SPECS: fx
        ("fxDecor", .bool(true)), ("musicSway", .bool(true)), ("seasonal", .bool(true)),   // 案 21・22・26・30 の飾り／案 25／案 27
        //
        // LANE-SPECS: touch
        ("petToss", .bool(true)), ("petPeek", .bool(false)), ("hoverInfo", .bool(true)),   // 案 24・23・19（ひょっこりだけ既定オフ：置いていた場所が変わるため）
        //
        // LANE-SPECS: clock
        ("clockOn", .bool(false)),   // クロックアクション（右ボタンを押したまま 8 方向）：入れると右クリックのメニューが「離したとき」に出るので、既定はオフ
        ("clockInvertY", .bool(false)),   // 2 本指スライドの上下を逆にする（外部のスクロール反転アプリ併用時用・既定オフ）
        //
        // LANE-SPECS: typefollow
        ("typeFollow", .bool(false)), ("typeFollowBack", .bool(true)), ("cursorFollow", .bool(false)),   // 入力欄のそばへ行く・カーソルについていく（キャラの居場所が変わるので、既定はオフ。docs/TYPE_FOLLOW.md）
        //
        // LANE-SPECS: update
        ("autoUpdate", .bool(true)),   // 自動アップデート確認（起動時と 1 日 1 回、GitHub Releases を確認。docs/AUTO_UPDATE.md）
        //
    ]
    static let moodNames = ["いつも通り", "おっとり", "元気", "甘えん坊", "しっかり者", "無口"]
    /// 歩く速さの 5 段階（散歩・カーソル追従の両方に反映。保存先は既存の walkSpeed: 0.5...2.0）
    static let walkSpeedSteps: [(value: Double, label: String)] = [
        (0.5, "すごくゆっくり"),
        (0.75, "ゆっくり"),
        (1.0, "ふつう"),
        (1.4, "はやい"),
        (2.0, "とてもはやい"),
    ]
    /// 現在の walkSpeed（任意の Double）に最も近い 5 段階の番号（0...4）
    static func walkSpeedLevel(for value: Double) -> Int {
        guard value.isFinite else { return 2 }
        var best = 2, bestDiff = Double.infinity
        for (i, s) in walkSpeedSteps.enumerated() {
            let d = abs(s.value - value)
            if d < bestDiff { bestDiff = d; best = i }
        }
        return best
    }
    static func walkSpeedValue(forLevel level: Int) -> Double {
        let i = min(max(level, 0), walkSpeedSteps.count - 1)
        return walkSpeedSteps[i].value
    }
    static let nameLimit = 20
    static let notification = Notification.Name("DeskpetPreferences")

    static func kind(_ key: String) -> Kind? { specs.first { $0.key == key }?.kind }
    static var defaultValues: [String: Any] {
        var d: [String: Any] = [:]
        for (k, kind) in specs {
            switch kind { case .bool(let v): d[k] = v; case .double(let v, _): d[k] = v; case .int(let v, _): d[k] = v; case .string(let v): d[k] = v }
        }
        return d
    }
    /// 範囲に収める。型は仕様のとおり（Double / Int / Bool / String）
    static func clamp(_ key: String, _ value: Any) -> Any? {
        switch kind(key) {
        case .double(_, let r)?: guard let v = (value as? Double) ?? (value as? Int).map(Double.init) else { return nil }; return min(max(v, r.lowerBound), r.upperBound)
        case .int(_, let r)?: guard let v = (value as? Int) ?? (value as? Double).map({ Int($0.rounded()) }) else { return nil }; return min(max(v, r.lowerBound), r.upperBound)
        case .bool?: return value as? Bool
        case .string?: guard let s = value as? String else { return nil }; return String(s.filter { !$0.isNewline }.prefix(nameLimit))
        case nil: return nil
        }
    }
    /// 新規キーだけを初期値に戻す（既存の設定・メモ・記録・位置には触れない）
    static func reset(_ d: UserDefaults) {
        for (k, _) in specs { d.removeObject(forKey: k) }
        for k in alsoReset { d.removeObject(forKey: k) }
    }
    /// 設定のリセットで一緒に忘れるもの：スクリプトの許可の記録（忘れると、また 1 本ずつ確認する＝安全側。F3）。旧 launcherApprovedHash は読まないが、残さない。
    /// clockApproved は、クロックアクションから許可したコマンドの記録（「よく使うもの」とは別の記録）
    static let alsoReset = ["launcherApproved", "launcherApprovedHash", "clockApproved"]
    /// 未登録キーの既定値だけ登録する（親が起動時に呼べる）
    static func register(_ d: UserDefaults = .standard) { d.register(defaults: defaultValues) }
}

/// 「文字を打つとき、入力欄のそばへ行く」の説明（許可の状態で変える。TypeFollow.swift）
enum TypeFollowText {
    static let base = "打ち始めると、入力している位置の右下（入らなければ横や上）へ寄ります。クロックアクションの「キー操作」と同じ許可で、入力欄の位置と種類だけを読みます（欄の中の文字は読みません）。パスワードの欄と、「じっとしている」の間は動きません。アプリによっては位置が分からず、動かないことがあります"
    static let noPermission = "いまは許可が無いので動きません（「クロックアクション」のページの「キー操作の許可」から許可できます）"
    static func detail(trusted: Bool) -> String { trusted ? base : base + "。" + noPermission }
}
// PURE-END

enum StudioPage: String, CaseIterable, Identifiable {
    case character, motion, display, watch, clock, ai, general
    var id: String { rawValue }
    var title: String {
        switch self { case .character: return "キャラ"; case .motion: return "動き・おしゃべり"; case .display: return "表示"
        case .watch: return "見守り・時間"; case .clock: return "クロックアクション"; case .ai: return "AI との会話"; case .general: return "一般" }
    }
    var subtitle: String {
        switch self { case .character: return "名前・性格・絵"; case .motion: return "散歩と話しかけ"; case .display: return "画面・見た目"
        case .watch: return "お知らせと作業時間"; case .clock: return "右ボタンを押したまま 8 方向の操作"; case .ai: return "プロファイル・モデル・利用料金"; case .general: return "起動・リセット" }
    }
    var symbol: String {
        switch self { case .character: return "heart.fill"; case .motion: return "figure.walk"; case .display: return "display"
        case .watch: return "bell.fill"; case .clock: return "scope"; case .ai: return "bubble.left.and.text.bubble.right.fill"; case .general: return "gearshape.fill" }
    }
    var tint: Color {
        switch self { case .character: return Color(red: 0.95, green: 0.45, blue: 0.62); case .motion: return Color(red: 0.98, green: 0.62, blue: 0.25)
        case .display: return Color(red: 0.30, green: 0.60, blue: 0.95); case .watch: return Color(red: 0.35, green: 0.75, blue: 0.50); case .clock: return Color(red: 0.22, green: 0.70, blue: 0.78)
        case .ai: return Color(red: 0.62, green: 0.45, blue: 0.95); case .general: return Color(red: 0.55, green: 0.58, blue: 0.65) }
    }
}

/// App 側のオン/オフ（既存メニューと同じ App のメソッドを呼ぶ）。App が無いとき（オフスクリーン描画）は defaults の値を見る
struct StudioFlag {
    let id: String, title: String, detail: String, key: String, fallback: Bool
    let get: (App) -> Bool, toggle: (App) -> Void
}
enum StudioFlags {
    static let all: [StudioFlag] = [
        StudioFlag(id: "chatty", title: "ときどき話しかける", detail: "放っておくと、ひとりごとを言います", key: "chatty", fallback: true, get: { $0.chatty }, toggle: { $0.toggleChat() }),
        StudioFlag(id: "gaze", title: "マウスを目で追う", detail: "カーソルの方を向きます", key: "gaze", fallback: true, get: { $0.gazeOn }, toggle: { $0.toggleGaze() }),
        StudioFlag(id: "perch", title: "窓の上に乗る", detail: "ウィンドウのふちに腰かけます", key: "perch", fallback: false, get: { $0.perch.enabled }, toggle: { $0.togglePerch() }),
        StudioFlag(id: "overlay", title: "なめらか表示（実験）", detail: "画面全体の透明な窓で描きます。GPU を少し使います", key: "overlay", fallback: false, get: { $0.overlay }, toggle: { $0.toggleOverlay() }),
        StudioFlag(id: "macWatch", title: "Mac の調子を見る", detail: "重い・熱いときに知らせます", key: "macWatch", fallback: true, get: { $0.macWatch.enabled }, toggle: { $0.toggleMacWatch() }),
        StudioFlag(id: "signals", title: "Claude Code・見張りの知らせ", detail: "終わった・止まったを教えます", key: "signals", fallback: true, get: { $0.signals.enabled }, toggle: { $0.toggleSignals() }),
        StudioFlag(id: "autoWatch", title: "重い処理を自動で見張る", detail: "長い処理の終わりを知らせます", key: "autoWatch", fallback: false, get: { $0.autoWatch.enabled }, toggle: { $0.toggleAutoWatch() }),
        StudioFlag(id: "quiet", title: "邪魔しないモード", detail: "画面共有・全画面・集中モード・通話中は黙ります", key: "quiet", fallback: true, get: { $0.quiet.enabled }, toggle: { $0.toggleQuiet() }),
        StudioFlag(id: "away", title: "離席したら眠る", detail: "戻ると「おかえり」と言います", key: "away", fallback: true, get: { $0.away.enabled }, toggle: { $0.toggleAway() }),
        StudioFlag(id: "calendar", title: "次の予定を知らせる", detail: "カレンダーへのアクセスを求めます", key: "calendar", fallback: false, get: { $0.calendar.enabled }, toggle: { $0.toggleCalendar() }),
        // LANE-FLAGS: perf
        //
        // LANE-FLAGS: guard
        //
        // LANE-FLAGS: assist
        //
        // LANE-FLAGS: bond
        //
        // LANE-FLAGS: fx
        //
        // LANE-FLAGS: touch
        //
    ]
    static func find(_ id: String) -> StudioFlag { all.first { $0.id == id }! }
}

// MARK: モデル
final class StudioModel: ObservableObject {
    weak var app: App?
    let defaults: UserDefaults
    @Published var page: StudioPage = .character
    @Published var tick = 0                                   // 変更を画面に伝える
    let hub: AIHub
    @Published var aiMessage: (text: String, ok: Bool)?
    // 親が配線する口（motion / companion 側の機能。未配線ならその操作は隠す）
    var hidePet: ((Int) -> Void)?, revealPet: (() -> Void)?, petHidden: (() -> Bool)?
    var moveToScreen: ((NSScreen) -> Void)?
    var manageCharacters: (() -> Void)?
    var checkUpdates: (() -> Void)?, installUpdate: (() -> Void)?, openReleases: (() -> Void)?
    var updateSnapshot: (() -> UpdaterSnapshot)?
    var meltypeStudio: MeltypeStudioActions?

    init(app: App?, defaults: UserDefaults = .standard) {
        self.app = app; self.defaults = defaults
        hub = AIHub(defaults:defaults)
    }
    func refresh() { objectWillChange.send(); tick += 1 }
    func notify() { NotificationCenter.default.post(name: StudioPrefs.notification, object: nil) }

    // 新規キー
    func bool(_ k: String) -> Bool { defaults.object(forKey: k) as? Bool ?? { if case .bool(let v)? = StudioPrefs.kind(k) { return v }; return false }() }
    func double(_ k: String) -> Double {
        if case .double(let v, let r)? = StudioPrefs.kind(k) { return min(max(defaults.object(forKey: k) as? Double ?? v, r.lowerBound), r.upperBound) }
        return 0
    }
    func int(_ k: String) -> Int {
        if case .int(let v, let r)? = StudioPrefs.kind(k) { return min(max(defaults.object(forKey: k) as? Int ?? v, r.lowerBound), r.upperBound) }
        return 0
    }
    func string(_ k: String) -> String { defaults.string(forKey: k) ?? "" }
    func set(_ k: String, _ v: Any) {
        guard let c = StudioPrefs.clamp(k, v) else { return }
        defaults.set(c, forKey: k); refresh(); notify()
    }
    func binding<T>(_ k: String, _ read: @escaping (String) -> T) -> Binding<T> {
        Binding(get: { read(k) }, set: { self.set(k, $0) })
    }

    // 既存の機能（App のメソッドを直接呼ぶ）
    func flag(_ id: String) -> Bool {
        let f = StudioFlags.find(id)
        if let app { return f.get(app) }
        return defaults.object(forKey: f.key) as? Bool ?? f.fallback
    }
    func setFlag(_ id: String, _ v: Bool) {
        let f = StudioFlags.find(id)
        if let app { if f.get(app) != v { f.toggle(app) } } else { defaults.set(v, forKey: f.key) }
        // カレンダーは許可待ちで戻ることがある。少し後にもう一度読む
        refresh(); notify()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }
    func flagBinding(_ id: String) -> Binding<Bool> { Binding(get: { self.flag(id) }, set: { self.setFlag(id, $0) }) }

    // ログイン
    var inBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    var loginInstalled: Bool { app?.installed ?? false }
    var loginStatus: SMAppService.Status { inBundle ? SMAppService.mainApp.status : .notFound }
    var loginOn: Bool { loginStatus == .enabled }
    func toggleLogin() { app?.toggleLogin(); refresh(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() } }

    // キャラの絵
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("deskpet/characters", isDirectory: true)
    }
    var characterFiles: [String] { CharacterNames.list((try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? []) }
    var chosenCharacter: String? { defaults.string(forKey: "character").flatMap { CharacterNames.isSafe($0) ? $0 : nil } }
    var currentSheetURL: URL? {
        if let n = chosenCharacter {
            let u = Self.folder.appendingPathComponent(n)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return Studio.defaultSheetURL
    }
    func pickCharacter(_ name: String) {
        guard let app else { return }
        let url: URL
        if name.isEmpty { guard let u = Studio.defaultSheetURL else { return }; url = u }
        else { guard CharacterNames.isSafe(name) else { return }; url = Self.folder.appendingPathComponent(name) }
        guard app.reloadSheet(url) else { aiMessage = ("この絵は読めませんでした。", false); return }
        if name.isEmpty { defaults.removeObject(forKey: "character") } else { defaults.set(name, forKey: "character") }
        app.speak(app.line("character_changed", "着替えました。"))
        refresh()
    }
    func openCharacterFolder() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.folder)
    }

    func confirmReset() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "設定を初期値に戻しますか？"
        a.informativeText = "選んだキャラ、メモ、記録、位置、AI の接続先は消えません。「よく使うもの」とクロックアクションのコマンドの許可は消えます（次から、また 1 本ずつ確認します）。"
        a.addButton(withTitle: "初期値に戻す"); a.addButton(withTitle: "やめる")
        if a.runModal() == .alertFirstButtonReturn { resetNew() }
    }
    func resetNew() {
        StudioPrefs.reset(defaults); refresh(); notify()
    }
}

// MARK: 部品
struct Pal {
    let dark: Bool
    var card: Color { dark ? Color.white.opacity(0.07) : Color.white.opacity(0.78) }
    var cardEdge: Color { dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06) }
    var divider: Color { dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07) }
    var contentBG: [Color] {
        dark ? [Color(red: 0.13, green: 0.12, blue: 0.17), Color(red: 0.10, green: 0.11, blue: 0.15)]
             : [Color(red: 0.985, green: 0.97, blue: 0.98), Color(red: 0.95, green: 0.96, blue: 0.985)]
    }
    var sideBG: [Color] {
        dark ? [Color(red: 0.25, green: 0.16, blue: 0.27), Color(red: 0.15, green: 0.15, blue: 0.27), Color(red: 0.11, green: 0.14, blue: 0.20)]
             : [Color(red: 1.0, green: 0.90, blue: 0.93), Color(red: 0.93, green: 0.91, blue: 1.0), Color(red: 0.88, green: 0.94, blue: 1.0)]
    }
}

struct Card<Content: View>: View {
    @Environment(\.colorScheme) var scheme
    let header: String?, footer: String?
    @ViewBuilder var content: Content
    init(_ header: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) { self.header = header; self.footer = footer; self.content = content() }
    var body: some View {
        let p = Pal(dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 6) {
            if let header { Text(header).font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary).textCase(nil).padding(.leading, 6) }
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(p.cardEdge, lineWidth: 0.5))
            if let footer { Text(footer).font(.system(size: 11)).foregroundColor(.secondary).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

struct Row<Trailing: View>: View {
    @Environment(\.colorScheme) var scheme
    let title: String, detail: String?
    var last = false
    @ViewBuilder var trailing: Trailing
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13))
                    if let detail { Text(detail).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 12)
                trailing
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            if !last { Rectangle().fill(Pal(dark: scheme == .dark).divider).frame(height: 0.5).padding(.leading, 14) }
        }
    }
}

struct ToggleRow: View {
    @ObservedObject var m: StudioModel
    let id: String
    var last = false
    var body: some View {
        let f = StudioFlags.find(id)
        Row(title: f.title, detail: f.detail, last: last) { Toggle("", isOn: m.flagBinding(id)).labelsHidden().toggleStyle(.switch) }
    }
}
struct KeyToggleRow: View {
    @ObservedObject var m: StudioModel
    let key: String, title: String, detail: String?
    var last = false
    var body: some View {
        Row(title: title, detail: detail, last: last) { Toggle("", isOn: m.binding(key, m.bool)).labelsHidden().toggleStyle(.switch) }
    }
}
struct SliderRow: View {
    @ObservedObject var m: StudioModel
    let key: String, title: String, detail: String?, range: ClosedRange<Double>, step: Double
    let format: (Double) -> String
    var last = false
    var body: some View {
        Row(title: title, detail: detail, last: last) {
            HStack(spacing: 8) {
                Slider(value: m.binding(key, m.double), in: range, step: step).frame(width: 170)
                Text(format(m.double(key))).font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary).frame(width: 52, alignment: .trailing)
            }
        }
    }
}
struct WalkSpeedRow: View {
    @ObservedObject var m: StudioModel
    var last = false
    var body: some View {
        let level = StudioPrefs.walkSpeedLevel(for: m.double("walkSpeed"))
        Row(title: "歩く速さ", detail: "散歩やカーソル追従の速さを 5 段階で選べます（1 ゆっくり 〜 5 はやい）", last: last) {
            HStack(spacing: 10) {
                Picker("", selection: Binding(
                    get: { StudioPrefs.walkSpeedLevel(for: m.double("walkSpeed")) },
                    set: { m.set("walkSpeed", StudioPrefs.walkSpeedValue(forLevel: $0)) }
                )) {
                    ForEach(0..<StudioPrefs.walkSpeedSteps.count, id: \.self) { i in
                        Text("\(i + 1)").tag(i)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 150)
                Text(StudioPrefs.walkSpeedSteps[level].label)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(width: 84, alignment: .trailing)
            }
        }
    }
}
struct StepRow: View {
    @ObservedObject var m: StudioModel
    let key: String, title: String, detail: String?, range: ClosedRange<Int>
    var last = false
    var body: some View {
        Row(title: title, detail: detail, last: last) {
            HStack(spacing: 6) {
                Text("\(m.int(key)) 分").font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary)
                Stepper("", value: m.binding(key, m.int), in: range).labelsHidden()
            }
        }
    }
}

struct PageHeader: View {
    let page: StudioPage
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: page.symbol).font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LinearGradient(colors: [page.tint.opacity(0.75), page.tint], startPoint: .top, endPoint: .bottom)))
            VStack(alignment: .leading, spacing: 1) {
                Text(page.title).font(.system(size: 22, weight: .bold, design: .rounded))
                Text(page.subtitle).font(.system(size: 12)).foregroundColor(.secondary)
            }
            Spacer()
        }
    }
}

/// キャラ絵の 1 コマ目（待機の絵）を切り出す。列数は 8 か 16、行数は 9 か 11（URL・更新日時ごとにキャッシュして毎描画の再デコードを防ぐ）
enum SheetFace {
    private static var cache: [String: (mtime: TimeInterval, image: NSImage)] = [:]
    static func image(_ url: URL?) -> NSImage? {
        guard let url else { return nil }
        let path = url.standardizedFileURL.path
        let mtime = ((try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date)?.timeIntervalSince1970 ?? 0
        if let hit = cache[path], hit.mtime == mtime { return hit.image }
        guard let img = NSImage(contentsOf: url),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = Double(cg.width), h = Double(cg.height)
        var cell: (Double, Double) = (w / 8, w / 8 * 208 / 192)
        for rows in [9.0, 11.0] {
            let ch = h / rows, cw = ch * 192 / 208, cols = w / cw
            if abs(cols - 8) < 0.15 || abs(cols - 16) < 0.3 { cell = (cw, ch); break }
        }
        guard let part = cg.cropping(to: CGRect(x: 0, y: 0, width: cell.0.rounded(), height: cell.1.rounded())) else { return nil }
        let out = NSImage(cgImage: part, size: NSSize(width: part.width, height: part.height))
        if cache.count > 16 { cache.removeAll() }
        cache[path] = (mtime, out)
        return out
    }
}

struct Sidebar: View {
    @ObservedObject var m: StudioModel
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let p = Pal(dark: scheme == .dark)
        let name = m.string("petName").trimmingCharacters(in: .whitespaces)
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color.white.opacity(scheme == .dark ? 0.16 : 0.85), Color.white.opacity(0)], center: .center, startRadius: 4, endRadius: 78))
                        .frame(width: 150, height: 150)
                    if let face = SheetFace.image(m.currentSheetURL) {
                        Image(nsImage: face).resizable().interpolation(.none).scaledToFit().frame(width: 112, height: 120)
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 4)
                    } else {
                        Image(systemName: "pawprint.fill").font(.system(size: 44)).foregroundColor(.secondary)
                    }
                }
                Text(name.isEmpty ? "デスクペット" : name).font(.system(size: 16, weight: .bold, design: .rounded))
                Text(StudioPrefs.moodNames[m.int("petMood")]).font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(scheme == .dark ? 0.12 : 0.6)))
            }
            .padding(.top, 38).padding(.bottom, 18)
            VStack(spacing: 3) {
                ForEach(StudioPage.allCases) { pg in
                    let on = m.page == pg
                    HStack(spacing: 10) {
                        Image(systemName: pg.symbol).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(pg.tint))
                        Text(pg.title).font(.system(size: 13, weight: on ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Color.white.opacity(scheme == .dark ? 0.14 : 0.72) : .clear))
                    .contentShape(Rectangle())
                    .onTapGesture { m.page = pg }
                }
            }
            .padding(.horizontal, 12)
            Spacer()
            Text("Deskpet").font(.system(size: 10, weight: .medium, design: .rounded)).foregroundColor(.secondary.opacity(0.8)).padding(.bottom, 12)
        }
        .frame(width: 210)
        .background(LinearGradient(colors: p.sideBG, startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

// MARK: ページ
struct CharacterPage: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("名前と性格", footer: "性格は、散歩やおしゃべりの頻度に少し影響します。") {
            Row(title: "名前", detail: nil) {
                TextField("デスクペット", text: m.binding("petName", m.string)).textFieldStyle(.roundedBorder).frame(width: 190)
            }
            Row(title: "性格", detail: nil, last: true) {
                Picker("", selection: m.binding("petMood", m.int)) {
                    ForEach(0..<StudioPrefs.moodNames.count, id: \.self) { Text(StudioPrefs.moodNames[$0]).tag($0) }
                }.labelsHidden().frame(width: 150)
            }
        }
        Card("大きさ・見え方") {
            SliderRow(m: m, key: "petScale", title: "大きさ", detail: nil, range: 0.5...1.8, step: 0.05) { String(format: "×%.2f", $0) }
            SliderRow(m: m, key: "petOpacity", title: "不透明度", detail: nil, range: 0.25...1, step: 0.05, format: { "\(Int(($0 * 100).rounded())) %" }, last: true)
        }
        Card("絵を選ぶ", footer: "~/Library/Application Support/deskpet/characters/ に webp / png を入れると、ここに並びます。") {
            let files = m.characterFiles
            Row(title: "いつもの", detail: nil, last: files.isEmpty) { check(m.chosenCharacter == nil) }
                .contentShape(Rectangle()).onTapGesture { m.pickCharacter("") }
            ForEach(Array(files.enumerated()), id: \.element) { i, f in
                Row(title: CharacterNames.title(f), detail: nil, last: i == files.count - 1) { check(m.chosenCharacter == f) }
                    .contentShape(Rectangle()).onTapGesture { m.pickCharacter(f) }
            }
        }
        HStack(spacing: 10) {
            Button("キャラのフォルダを開く…") { m.openCharacterFolder() }
            if m.manageCharacters != nil { Button("キャラと台詞の管理…") { m.manageCharacters?() } }
        }
        // LANE-STUDIO-CharacterPage（自分のカードを 1 行で足す。10 個を超えるなら Group で包む）
        BondBirthdayCard(m: m)                                       // 案 28（StudioBond.swift）
    }
    @ViewBuilder func check(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundColor(on ? .accentColor : .secondary.opacity(0.5)).font(.system(size: 15))
    }
}

struct MotionPage: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("散歩") {
            WalkSpeedRow(m: m)
            SliderRow(m: m, key: "walkRate", title: "散歩の頻度", detail: "0 にすると散歩しません", range: 0...2, step: 0.1) { String(format: "×%.1f", $0) }
            KeyToggleRow(m: m, key: "petStill", title: "じっとしている", detail: "歩き回らず、その場に居ます")
            ToggleRow(m: m, id: "perch")
            KeyToggleRow(m: m, key: "typeFollow", title: "文字を打つとき、入力欄のそばへ行く", detail: TypeFollowText.detail(trusted: ClockKeys.trusted))
            KeyToggleRow(m: m, key: "typeFollowBack", title: "打ち終わったら元の場所へ戻る", detail: "30 秒打たなければ戻ります。切ると、入力欄のそばに残ります（カーソル追従中はその場に残ります）")
            KeyToggleRow(m: m, key: "cursorFollow", title: "カーソルについていく（右下に待機）", detail: "マウスを動かすと少し遅れて右下へついてきます。操作や文字を読む邪魔にならないよう、画面端では反対側へ避けます")
            KeyToggleRow(m: m, key: "petDodge", title: "マウスが近づくとよける", detail: nil, last: true)
        }
        Card("おしゃべり") {
            ToggleRow(m: m, id: "chatty")
            SliderRow(m: m, key: "chatRate", title: "話しかける頻度", detail: nil, range: 0.25...2, step: 0.05) { String(format: "×%.2f", $0) }
            ToggleRow(m: m, id: "gaze")
            KeyToggleRow(m: m, key: "petChime", title: "お知らせの音", detail: "作業の区切りなどで小さな音を鳴らします", last: true)
        }
        Card("吹き出し") {
            SliderRow(m: m, key: "bubbleSeconds", title: "表示する長さ", detail: "長い文は自動で延長します", range: 3...20, step: 1) { "\(Int($0)) 秒" }
            SliderRow(m: m, key: "bubbleFont", title: "文字の大きさ", detail: nil, range: 12...22, step: 1, format: { "\(Int($0)) pt" }, last: true)
        }
        // LANE-STUDIO-MotionPage（自分のカードを 1 行で足す。10 個を超えるなら Group で包む）
        FxCard(m: m)                                             // 案 21・22・25・26・27・30（FxCards.swift）
        TouchCard(m: m)                                          // 案 24・23・19（StudioTouch.swift）
    }
}

struct DisplayPage: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        let screens = NSScreen.screens
        Card("表示する画面", footer: screens.count < 2 ? "画面が 1 つのときは、ここは切り替えられません。" : nil) {
            let here = m.app?.petScreen
            ForEach(Array(screens.enumerated()), id: \.offset) { i, s in
                Row(title: s.localizedName, detail: "\(Int(s.frame.width)) × \(Int(s.frame.height))" + (s == NSScreen.main ? "・メイン" : ""), last: i == screens.count - 1) {
                    Image(systemName: (here == s || (here == nil && i == 0)) ? "checkmark.circle.fill" : "circle")
                        .foregroundColor((here == s || (here == nil && i == 0)) ? .accentColor : .secondary.opacity(0.5)).font(.system(size: 15))
                }
                .contentShape(Rectangle()).onTapGesture { m.moveToScreen?(s); m.refresh() }
            }
        }
        Card("重なり方") {
            KeyToggleRow(m: m, key: "petTop", title: "いつも手前に表示", detail: "ほかの窓より上に居ます")
            KeyToggleRow(m: m, key: "petPass", title: "クリックを通す", detail: "キャラの下の窓を操作できます。キャラには触れません")
            KeyToggleRow(m: m, key: "petFade", title: "マウスが近いと薄くする", detail: nil)
            KeyToggleRow(m: m, key: "petShareHide", title: "Zoom の画面共有中は隠れる", detail: "検出には数秒かかります。機密画面は共有前に手動で隠してください")
            ToggleRow(m: m, id: "overlay")
            KeyToggleRow(m: m, key: "petEco", title: "省エネ（自動）", detail: "低電力モードや本体が熱いときに、動きを控えめにして Mac の負担を減らします。なめらかな絵は動きが少し粗くなります")
            KeyToggleRow(m: m, key: "petEcoBattery", title: "電池のときも省エネ", detail: "電池で動いているときも、同じように省エネにします（「省エネ（自動）」がオンのとき）")
            KeyToggleRow(m: m, key: "petIdlePause", title: "止まっている間は更新を休む", detail: "キャラが動いていないあいだは画面の更新を休んで、Mac の負担を減らします。動きがおかしいときはオフにしてください", last: true)
        }
        if m.hidePet != nil {
            Card("ちょっと隠す", footer: "メニューバーのメニューからも戻せます。") {
                let hidden = m.petHidden?() ?? false
                Row(title: hidden ? "いま隠れています" : "隠れてもらう", detail: nil, last: true) {
                    if hidden { Button("出てきてもらう") { m.revealPet?(); m.refresh() } }
                    else {
                        Menu("隠す") {
                            Button("30 分") { m.hidePet?(30); m.refresh() }
                            Button("1 時間") { m.hidePet?(60); m.refresh() }
                            Button("ずっと") { m.hidePet?(0); m.refresh() }
                        }.frame(width: 80)
                    }
                }
            }
        }
        // LANE-STUDIO-DisplayPage（自分のカードを 1 行で足す。10 個を超えるなら Group で包む）
    }
}

struct WatchPage: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("見守り") {
            ToggleRow(m: m, id: "signals")
            ToggleRow(m: m, id: "autoWatch")
            ToggleRow(m: m, id: "macWatch")
            ToggleRow(m: m, id: "calendar")
            ToggleRow(m: m, id: "away")
            ToggleRow(m: m, id: "quiet", last: true)
        }
        Card("ポモドーロ", footer: "メニューの「ポモドーロ」で始めたときの長さです。") {
            StepRow(m: m, key: "workMinutes", title: "作業", detail: nil, range: 1...90)
            StepRow(m: m, key: "restMinutes", title: "休憩", detail: nil, range: 1...30, last: true)
        }
        // LANE-STUDIO-WatchPage（自分のカードを 1 行で足す。10 個を超えるなら Group で包む）
        GuardCard(m: m)
        BreakCareCard(m: m)
        KeyCountCard(m: m)                                       // 案 13（StudioBond.swift）
    }
}

struct GeneralPage: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("起動", footer: m.loginInstalled ? (m.loginStatus == .requiresApproval ? "システム設定の「ログイン項目」で許可してください。" : nil) : "./build.sh install で入れた deskpet.app から起動したときだけ使えます。") {
            Row(title: "ログイン時に起動", detail: nil) {
                Toggle("", isOn: Binding(get: { m.loginOn || m.loginStatus == .requiresApproval }, set: { _ in m.toggleLogin() }))
                    .labelsHidden().toggleStyle(.switch).disabled(!m.loginInstalled)
            }
            KeyToggleRow(m: m, key: "withMeltype", title: "Meltype と一緒に動く",
                         detail: "Meltype が動いていない間は隠れ、動き出すと出てきます。メニューバーのメニューから呼び戻せます", last: true)
        }
        Card("リセット", footer: "名前・性格・大きさ・動き・吹き出し・作業時間などの設定を初期値に戻します。選んだキャラ、メモ、記録、位置、AI の接続先は消しません。") {
            Row(title: "設定を初期値に戻す", detail: nil, last: true) {
                Button("リセット…") { m.confirmReset() }
            }
        }
        // LANE-STUDIO-GeneralPage（自分のカードを 1 行で足す。10 個を超えるなら Group で包む）
        MeltypeBridgeCard(m: m)
        UpdateCard(m: m)
        WeatherCard(m: m)
    }
}

struct StudioView: View {
    @ObservedObject var m: StudioModel
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let p = Pal(dark: scheme == .dark)
        let _ = m.tick                                         // ビューツリーを破壊せず、変更通知だけで再描画する
        HStack(spacing: 0) {
            Sidebar(m: m)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        PageHeader(page: m.page).id("studio-top")
                        switch m.page {
                        case .character: CharacterPage(m: m)
                        case .motion: MotionPage(m: m)
                        case .display: DisplayPage(m: m)
                        case .watch: WatchPage(m: m)
                        case .clock: ClockPage(m: m)           // クロックアクション（StudioClock.swift）
                        case .ai: AISettings(hub:m.hub)
                        case .general: GeneralPage(m: m)
                        }
                    }
                    .padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: m.page) { _ in proxy.scrollTo("studio-top", anchor: .top) }
            }
            .background(LinearGradient(colors: p.contentBG, startPoint: .top, endPoint: .bottom))
        }
    }
}

// MARK: 窓
final class Studio: NSObject, NSWindowDelegate {
    weak var app: App?
    let model: StudioModel
    private var window: NSWindow?
    /// 親が配線する口（motion / companion の機能）
    var hidePet: ((Int) -> Void)? { get { model.hidePet } set { model.hidePet = newValue } }
    var revealPet: (() -> Void)? { get { model.revealPet } set { model.revealPet = newValue } }
    var petHidden: (() -> Bool)? { get { model.petHidden } set { model.petHidden = newValue } }
    var moveToScreen: ((NSScreen) -> Void)? { get { model.moveToScreen } set { model.moveToScreen = newValue } }
    var manageCharacters: (() -> Void)? { get { model.manageCharacters } set { model.manageCharacters = newValue } }
    var checkUpdates: (() -> Void)? { get { model.checkUpdates } set { model.checkUpdates = newValue } }
    var installUpdate: (() -> Void)? { get { model.installUpdate } set { model.installUpdate = newValue } }
    var openReleases: (() -> Void)? { get { model.openReleases } set { model.openReleases = newValue } }
    var updateSnapshot: (() -> UpdaterSnapshot)? { get { model.updateSnapshot } set { model.updateSnapshot = newValue } }
    var meltypeStudio: MeltypeStudioActions? { get { model.meltypeStudio } set { model.meltypeStudio = newValue } }

    init(app: App) {
        self.app = app
        model = StudioModel(app: app)
        super.init()
    }

    func show(page: StudioPage? = nil) {
        if let page { model.page = page }
        model.hub.refreshBill(); model.hub.refreshKey(); model.refresh()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 580), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: StudioView(m: model))
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: オフスクリーン描画（実 UI を画像にして確かめる）
    static var sheetOverride: URL?
    static var defaultSheetURL: URL? { sheetOverride ?? Bundle.main.url(forResource: "sheet", withExtension: "webp") }

    /// 指定ページの実 UI を、窓を出さずに画像にする。App が無くても描ける（defaults の値を見る）
    static func render(page: StudioPage, dark: Bool, size: CGSize = CGSize(width: 780, height: 580), scale: CGFloat = 1) -> NSImage? {
        let model = StudioModel(app: nil)
        model.page = page
        let host = NSHostingView(rootView: StudioView(m: model).environment(\.colorScheme, dark ? .dark : .light))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))     // 画像・レイアウトが落ち着くのを待つ
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        let img = NSImage(size: size)
        img.addRepresentation(rep)
        return img
    }

    @discardableResult
    static func writePNG(_ image: NSImage, to url: URL) -> Bool {
        guard let t = image.tiffRepresentation, let r = NSBitmapImageRep(data: t), let png = r.representation(using: .png, properties: [:]) else { return false }
        do { try png.write(to: url); return true } catch { return false }
    }
}