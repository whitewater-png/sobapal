// クロックアクションの設定ページ（Studio.swift の StudioView から呼ぶ）。App には依存せず、StudioModel と clock.json だけを使う。
// JWCAD のクロックメニューのように、8 方向のダイヤルから方向を選んで、操作を決める。
// 状態は画面の外（ClockEditor）に持つ：設定画面は、スイッチを切り替えるたびに作り直されるので、入力途中の内容を画面側に置くと消えてしまう。
import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class ClockEditor: ObservableObject {
    static let shared = ClockEditor()
    /// 確認用に差し替えられる（既定は本物の保存先：DESKPET_SUPPORT_DIR があればそこ）
    var fileURL: URL = DeskpetPaths.support.appendingPathComponent("clock.json")

    @Published private(set) var slots: [LauncherEntry?] = Array(repeating: nil, count: 8)
    @Published private(set) var appSlots: [String: [LauncherEntry?]] = [:]
    @Published var selectedAppID: String? = nil
    @Published private(set) var notices: [String] = []
    /// 一覧（clock.json）が、いま読めない。画面に、ボタンが押せない理由を出すために持つ（入力欄には、最後に読めた内容が出ている）
    @Published private(set) var unreadable = false
    @Published private(set) var trusted = false
    @Published var selected = 0
    // 選んでいる方向の入力（「この方向に設定」を押すまで、ファイルには書かない）
    @Published var name = ""
    @Published var kind = ""
    @Published var target = ""
    @Published var message: (text: String, ok: Bool)?
    private var observer: NSObjectProtocol?

    static let clockFaces = ["12 時", "1 時半", "3 時", "4 時半", "6 時", "7 時半", "9 時", "10 時半"]

    init() {
        reload()
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.refreshTrust() }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    var dirTitle: String { "\(ClockLogic.dirNames[selected])（\(Self.clockFaces[selected])）" }

    /// 危ない組み合わせの注意（キー操作のときだけ）。画面の「注意：…」の元で、試験で確かめる
    var dangerNote: String? { kind == "key" ? ClockLogic.danger(target) : nil }
    var check: (entry: LauncherEntry?, problem: String?) { ClockLogic.check(name: name, kind: kind, target: target) }
    var isBlank: Bool { name.isEmpty && kind.isEmpty && target.isEmpty }
    var activeProfileSlots: [LauncherEntry?] {
        if let id = selectedAppID { return appSlots[id] ?? Array(repeating: nil, count: 8) }
        return slots
    }
    var registeredAppIDs: [String] { appSlots.keys.sorted() }

    /// 入力が、保存済みの内容とちがう（まだ設定していない）。比べる先は、入力欄と同じ「最後に読めた内容」。
    /// 一覧が読めない間、画面の `slots` は全部空に見えるが、入力欄には最後に読めた内容が出ている。`slots` と比べると、
    /// 触っていない入力欄でも「ちがう」になり、前の内容のまま「この方向に設定」を押して、1 方向だけの一覧に書き換えてしまう。
    /// 読めるときは `slots` と `lastGood` は同じ値なので、これまでの動きは変わらない
    var dirty: Bool { check.entry != activeLastGood[selected] }
    var allEmpty: Bool { activeProfileSlots.allSatisfy { $0 == nil } }

    func refreshTrust() { trusted = ClockKeys.trusted }

    /// ファイルを読み直す。選んでいる方向の中身が外から変わったときだけ、入力欄も入れ替える（入力途中の内容を消さない。
    /// 全部空にした入力欄も、書きかけとして残す）
    /// 最後に「読めた」ときの保存済みの内容。一覧が読めない間は、画面には「全部空」と出すが、入力欄や書きかけが、
    /// 外から変わったのか（入れ替える）、読めなかっただけなのか（そのまま）を、この内容と比べて決める
    private var lastGood: [LauncherEntry?] = Array(repeating: nil, count: 8)
    private var lastGoodAppSlots: [String: [LauncherEntry?]] = [:]
    /// 追加直後や全方向クリア直後の「空のアプリ別プロファイル」をメモリ上で保持する（clock.json は空のアプリ別プロファイルを書き出さないため）
    private var pendingEmptyProfiles: Set<String> = []

    private func lastGoodSlots(for appID: String?) -> [LauncherEntry?] {
        if let id = appID { return lastGoodAppSlots[id] ?? Array(repeating: nil, count: 8) }
        return lastGood
    }
    private var activeLastGood: [LauncherEntry?] { lastGoodSlots(for: selectedAppID) }

    private func mergedWithPending(_ loadedApps: [String: [LauncherEntry?]]) -> [String: [LauncherEntry?]] {
        var merged = loadedApps
        for bid in pendingEmptyProfiles where merged[bid] == nil {
            merged[bid] = Array(repeating: nil, count: 8)
        }
        return merged
    }

    /// 一覧が読めないときは、入力欄も書きかけも書き換えない（保存済みが「空」に見えているだけ）。読めるようになったとき、
    /// 最後に読めた内容と同じなら、そのまま残す
    func reload() {
        let l = ClockStore.read(fileURL), old = activeLastGood[selected]
        let mergedApps = mergedWithPending(l.appSlots)
        slots = l.slots; appSlots = mergedApps; notices = ClockLogic.notices(l); unreadable = l.unreadable
        if !l.unreadable {
            lastGood = l.slots; lastGoodAppSlots = mergedApps
            if old != activeProfileSlots[selected] { loadDraft() }
            dropStaleDrafts()
        }
        refreshTrust()
    }
    /// 保存済みの内容が変わった方向の書きかけは、もう戻さない（捨てる）。外から書き換えて元に戻したときに、古い書きかけが戻ってくるのも防ぐ。
    /// 呼ぶのは、一覧が読めたとき（slots と lastGood が同じ値になった直後）だけ。読めない間は呼ばない（読めない間に、書きかけを捨てないため）
    private func dropStaleDrafts() { drafts = drafts.filter { $0.value.base == lastGoodSlots(for: $0.key.appID)[$0.key.dir] } }

    // ---- 方向ごとの書きかけ ----
    // 方向を切り替えるとき、入力欄が保存済みの内容とちがえば、その方向の書きかけとして取っておく（メモリの中だけ。ファイルには、
    // 「この方向に設定」を押すまで書かない）。戻ってきたら、書きかけを入力欄へ戻す。取っておいたあとに、その方向の保存済みの内容が
    // 外から変わっていたら、古い書きかけは捨てて、新しい保存済みの内容を出す（選んでいる方向の規則と同じ）。
    // 選んでいる方向の書きかけは、入力欄そのもの（drafts には、選んでいる方向を入れない）
    private struct DraftKey: Hashable { let appID: String?; let dir: Int }
    private struct Draft { var base: LauncherEntry?; var name: String; var kind: String; var target: String }
    private var drafts: [DraftKey: Draft] = [:]

    private func savedFields(_ i: Int) -> (name: String, kind: String, target: String) {
        let s = activeLastGood[i]; return (s?.name ?? "", s?.kind ?? "", s?.target ?? "")
    }
    /// 入力欄が、保存済みの内容とちがう（全部空にしたことも含む。「まだ使えない」書きかけも含む）
    var fieldsChanged: Bool { let s = savedFields(selected); return name != s.name || kind != s.kind || target != s.target }
    /// 選んでいる方向のほかに、まだ設定していない書きかけがある方向の数（保存済みの内容が外から変わった方向は、数えない）
    var otherDraftCount: Int {
        drafts.filter { $0.key.appID == selectedAppID && $0.key.dir != selected && $0.value.base == activeLastGood[$0.key.dir] }.count
    }
    func hasDraft(_ i: Int) -> Bool {
        i == selected ? fieldsChanged : (drafts[DraftKey(appID: selectedAppID, dir: i)].map { $0.base == activeLastGood[i] } ?? false)
    }

    private func stashCurrentDraft() {
        let key = DraftKey(appID: selectedAppID, dir: selected)
        if fieldsChanged { drafts[key] = Draft(base: activeLastGood[selected], name: name, kind: kind, target: target) } else { drafts[key] = nil }
    }

    func select(_ i: Int) {
        guard (0..<8).contains(i) else { return }
        reload()                                              // ページを開いたまま、外から書き換えられていないか見る（0.2 ms ほど）。古い書きかけを、ここで捨てる
        stashCurrentDraft()
        selected = i; loadDraft(); message = nil
    }

    /// 編集対象プロファイルを切り替える（nil ＝ 共通、非 nil ＝ 特定アプリの bundleIdentifier）
    func selectProfile(_ bundleID: String?) {
        let trimmed = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetID = (trimmed?.isEmpty == false) ? trimmed : nil
        reload()
        stashCurrentDraft()
        selectedAppID = targetID
        loadDraft()
        message = nil
    }

    /// 新しいアプリプロファイル（空の 8 方向）を追加して選択状態にし保存する
    func addAppProfile(_ bundleID: String) {
        let bid = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bid.isEmpty else { return }
        reload()
        stashCurrentDraft()
        let current = ClockStore.read(fileURL)
        if current.appSlots[bid] == nil {
            pendingEmptyProfiles.insert(bid)
        }
        selectedAppID = bid
        commit(current.slots, appSlots: current.appSlots, ok: "「\(Self.appDisplayName(for: bid))」のプロファイルを追加しました")
    }

    /// アプリプロファイルを削除して共通へ戻し保存する
    func removeAppProfile(_ bundleID: String) {
        let bid = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bid.isEmpty else { return }
        pendingEmptyProfiles.remove(bid)
        drafts = drafts.filter { $0.key.appID != bid }
        let current = ClockStore.read(fileURL)
        var nextApps = current.appSlots
        nextApps.removeValue(forKey: bid)
        if selectedAppID == bid { selectedAppID = nil }
        commit(current.slots, appSlots: nextApps, ok: "「\(Self.appDisplayName(for: bid))」の設定を削除しました")
    }

    /// 選んでいる方向の入力欄を、書きかけ（あれば）か、保存済みの内容にする。書きかけは、ここで入力欄へ移す
    private func loadDraft() {
        let key = DraftKey(appID: selectedAppID, dir: selected)
        if let d = drafts.removeValue(forKey: key), d.base == activeLastGood[selected] {
            name = d.name; kind = d.kind; target = d.target; return
        }
        let s = savedFields(selected)
        name = s.name; kind = s.kind; target = s.target
    }

    /// いまの入力を、選んでいる方向に設定する
    func apply() {
        let r = check
        guard let entry = r.entry else { message = (r.problem ?? "この内容は使えません", false); return }
        let current = ClockStore.read(fileURL)                // 保存の直前に読み直す（開いたあとに外から書き換えられた方向を消さない）
        if let id = selectedAppID {
            var nextApps = current.appSlots
            var list = nextApps[id] ?? Array(repeating: nil, count: 8)
            list[selected] = entry
            nextApps[id] = list
            pendingEmptyProfiles.remove(id)
            commit(current.slots, appSlots: nextApps, ok: "\(dirTitle)に「\(entry.name)」を設定しました")
        } else {
            var next = current.slots; next[selected] = entry
            commit(next, appSlots: current.appSlots, ok: "\(dirTitle)に「\(entry.name)」を設定しました")
        }
    }
    func clear() {
        let current = ClockStore.read(fileURL)
        if let id = selectedAppID {
            var nextApps = current.appSlots
            var list = nextApps[id] ?? Array(repeating: nil, count: 8)
            list[selected] = nil
            if list.allSatisfy({ $0 == nil }) {
                nextApps.removeValue(forKey: id)
                pendingEmptyProfiles.insert(id)
            } else {
                nextApps[id] = list
            }
            commit(current.slots, appSlots: nextApps, ok: "\(dirTitle)を空にしました（共通を継承します）")
        } else {
            var next = current.slots; next[selected] = nil
            commit(next, appSlots: current.appSlots, ok: "\(dirTitle)を空にしました")
        }
    }
    /// 全部空のときだけ、見本の 8 個を入れる。画面を開いたあとに、外から足された内容を消さないよう、入れる直前にファイルを読み直して確かめる
    func loadSample() {
        let current = ClockStore.read(fileURL)
        guard current.slots.allSatisfy({ $0 == nil }) else {
            let old = activeLastGood[selected]
            let mergedApps = mergedWithPending(current.appSlots)
            slots = current.slots; appSlots = mergedApps
            lastGood = current.slots; lastGoodAppSlots = mergedApps
            notices = ClockLogic.notices(current); unreadable = current.unreadable
            if old != activeProfileSlots[selected] { loadDraft() }            // 入力途中の内容は、見本を入れないときは消さない（中身が外から変わったときだけ入れ替える）
            dropStaleDrafts()
            message = ("すでに設定があるので、見本は入れませんでした（いまの内容を表示しました）", false)
            return
        }
        let loses = fieldsChanged || otherDraftCount > 0       // 見本は全部の方向に入るので、入力の途中の内容は、どの方向のものも消える
        commit(ClockLogic.sample, appSlots: current.appSlots, ok: "見本を入れました（上＝コピー、下＝貼り付け）" + (loses ? "。入力の途中だった内容は、見本に入れ替わりました" : ""))
    }

    /// 書いて、読み戻して、合っていることを確かめる。読めなかった項目があったときは、別のファイルに残したことを伝える
    private func commit(_ next: [LauncherEntry?], appSlots nextAppSlots: [String: [LauncherEntry?]], ok text: String) {
        let before = ClockStore.read(fileURL)
        let hadBroken = before.unreadable || before.invalid > 0 || before.unknown > 0
        guard ClockStore.write(next, appSlots: nextAppSlots, to: fileURL) else { message = ("保存できませんでした（\(fileURL.path)）", false); return }
        let back = ClockStore.read(fileURL)
        let expectedApps = nextAppSlots.filter { $0.value.contains(where: { $0 != nil }) }
        guard back.slots == next && back.appSlots == expectedApps else { message = ("保存しましたが、保存した内容を読み直したら、ちがっていました。ファイルを見てください", false); reload(); return }
        let mergedApps = mergedWithPending(back.appSlots)
        slots = back.slots; appSlots = mergedApps; lastGood = back.slots; lastGoodAppSlots = mergedApps
        notices = ClockLogic.notices(back); unreadable = back.unreadable; loadDraft(); dropStaleDrafts()
        message = (text + (hadBroken ? "。読めなかった中身は、同じフォルダの clock.broken-… に残してあります" : ""), true)
    }

    /// bundleIdentifier からアプリの表示名を引く（起動中 → インストール済み → bundleID そのまま）
    static func appDisplayName(for bundleID: String) -> String {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }),
           let name = running.localizedName, !name.isEmpty {
            return name
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = url.deletingPathExtension().lastPathComponent
            if !name.isEmpty { return name }
        }
        return bundleID
    }

    /// 起動中の通常アプリ（.regular）の bundleIdentifier と表示名の一覧
    static func runningRegularApps() -> [(bundleID: String, name: String)] {
        var seen = Set<String>()
        var result: [(bundleID: String, name: String)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bid = app.bundleIdentifier, !bid.isEmpty, seen.insert(bid).inserted else { continue }
            let name = (app.localizedName?.isEmpty == false) ? app.localizedName! : bid
            result.append((bundleID: bid, name: name))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func usePreset(_ p: (name: String, chord: String)) {
        kind = "key"; target = p.chord
        if name.isEmpty || ClockLogic.keyPresets.contains(where: { $0.name == name }) || ClockLogic.deskpetActions.contains(where: { $0.name == name }) { name = p.name }
    }

    func selectDeskpetAction(_ id: String) {
        kind = "deskpet"; target = id
        if let a = ClockLogic.deskpetActions.first(where: { $0.id == id }),
           name.isEmpty || ClockLogic.deskpetActions.contains(where: { $0.name == name }) || ClockLogic.keyPresets.contains(where: { $0.name == name }) {
            name = a.name
        }
    }

    /// アプリ・フォルダを選ぶ（macOS の選択画面）。パスは ~ から書く
    func choosePath() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false; panel.canCreateDirectories = false
        if kind == "app" {
            panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowedContentTypes = [.applicationBundle]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        } else {
            panel.canChooseFiles = false; panel.canChooseDirectories = true
            panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        target = (url.path as NSString).abbreviatingWithTildeInPath
        if name.isEmpty { name = String(url.deletingPathExtension().lastPathComponent.prefix(ClockLogic.nameLimit)) }
    }

    func revealFile() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: fileURL.path) { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }
        else { NSWorkspace.shared.open(fileURL.deletingLastPathComponent()) }
    }

    func askAccessibility() {
        if trusted { ClockKeys.openSettings() } else { ClockKeys.prompt() }
        for s in [1.0, 4.0] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in self?.refreshTrust() } }
    }
}

// MARK: ページ
struct ClockPage: View {
    @ObservedObject var m: StudioModel
    @ObservedObject var e = ClockEditor.shared
    var body: some View {
        Group {
            Card("クロックアクション", footer: "キャラの上で右ボタンを押したまま、8 方向のどれかへ動かして離すと、その方向に決めた操作を実行します。動かさずに離したときは、ふつうの右クリックのメニューが出ます（オンにすると、メニューは「離したとき」に出ます。Control を押しながらクリックしたときは、これまでどおりすぐ出ます）。") {
                KeyToggleRow(m: m, key: "clockOn", title: "右ボタンを押したまま 8 方向", detail: "動かして離すと、決めた操作を実行します。中央の円の中で離すと、何も起きません", last: true)
            }
            Card("ダイヤル", footer: "方向をクリックして、操作を決めます。アプリ・フォルダ・ページ・コマンドは「よく使うもの」と同じ決まりです（コマンドは、実行の前に 1 本ずつ全文を見せて確認します）。") {
                VStack(spacing: 12) {
                    ClockProfileBar(e: e)
                    Divider()
                    ClockDialPicker(e: e)
                    ClockSlotForm(e: e)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
            }
            Card("キー操作の許可", footer: "Deskpet はキーを送るだけで、打ったキーの内容や画面の中身は読みません。送れるのは、⌘（cmd）か ⌃（ctrl）を含む組み合わせ・Return などに ⌘（cmd）・⌃（ctrl）・⌥（opt）のどれか 1 つを付けた組み合わせ・矢印や F キーなどの操作キーだけで、文字そのものは送れません。英字と数字は、いま使っているキー配列で、その文字が出るキーを探して送ります（見つからないときは送りません）。この許可は強いものです（許可すると、Deskpet が、ほかのアプリへキーを送れるようになります）。同じ許可で、「動き・おしゃべり」の「文字を打つとき、入力欄のそばへ行く」（既定オフ）をオンにしたときだけ、入力欄の位置と種類を読みます（欄の中の文字は読みません）。心配なときは、許可せずに、ほかの種類だけをお使いください。Deskpet を作り直して入れ替えたあとは、許可が外れることがあります。そのときは、システム設定の「アクセシビリティ」で Deskpet のスイッチをいったん切って、もう一度入れてください（この手順は、ふつうに使う Mac では、まだ確かめていません）。許可は macOS 側のものなので、設定のリセットでは変わりません。") {
                Row(title: "アクセシビリティの許可", detail: e.trusted ? "許可されています" : "まだ許可されていません。「キー操作」を使うときに要ります（「入力欄のそばへ行く」も、この許可があるときだけ動きます）。ほかの種類は、許可なしで動きます", last: true) {
                    Button(e.trusted ? "システム設定を開く" : "許可を求める…") { e.askAccessibility() }
                }
            }
            Card("一覧のファイル", footer: e.notices.isEmpty ? "clock.json に、方向ごとに書いてあります。手で書き換えてもかまいません（読めなかった項目は、飛ばして件数を出します）。" : e.notices.joined(separator: "\n")) {
                Row(title: "clock.json を Finder で見る", detail: nil, last: true) { Button("開く") { e.revealFile() } }
            }
            Card("トラックパッド") {
                KeyToggleRow(m: m, key: "clockInvertY", title: "2 本指スライドの上下を逆にする", detail: "スクロール反転アプリなどで上下が逆に動くときにオンにします", last: true)
            }
        }
        .onAppear { e.reload() }
    }
}

/// 編集対象プロファイル（共通 / 前面アプリ別）の切替・追加・削除バー
struct ClockProfileBar: View {
    @ObservedObject var e: ClockEditor
    var body: some View {
        let running = ClockEditor.runningRegularApps().filter { e.appSlots[$0.bundleID] == nil }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("編集対象").font(.system(size: 12)).foregroundColor(.secondary)
                Picker("", selection: Binding(
                    get: { e.selectedAppID ?? "" },
                    set: { e.selectProfile($0.isEmpty ? nil : $0) }
                )) {
                    Text("共通（すべて）").tag("")
                    ForEach(e.registeredAppIDs, id: \.self) { bid in
                        Text("\(ClockEditor.appDisplayName(for: bid))（\(bid)）").tag(bid)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 230)
                Menu("起動中のアプリを追加…") {
                    if running.isEmpty {
                        Text("追加できる起動中のアプリがありません")
                    } else {
                        ForEach(running, id: \.bundleID) { app in
                            Button("\(app.name)（\(app.bundleID)）") { e.addAppProfile(app.bundleID) }
                        }
                    }
                }
                .controlSize(.small)
                .fixedSize()
                if let bid = e.selectedAppID {
                    Button("このアプリ設定を削除") { e.removeAppProfile(bid) }
                        .controlSize(.small)
                }
                Spacer(minLength: 0)
            }
            if e.selectedAppID != nil {
                Text("このアプリが前面にあるときだけ上書きされます。未設定の方向は共通を継承します。")
                    .font(.system(size: 11)).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 8 方向のダイヤル。クリックした方向を選ぶ（実際の右ドラッグと同じ向きの決め方：ClockLogic.sector）
struct ClockDialPicker: View {
    @ObservedObject var e: ClockEditor
    static let size: CGFloat = 280

    var body: some View {
        let R = Self.size / 2, innerRatio = ClockLogic.deadRadius / ClockLogic.ringRadius, dead = R * innerRatio, labelR = R * 0.70
        ZStack {
            Circle().fill(Color.primary.opacity(0.06))
            ForEach(0..<8, id: \.self) { i in
                ClockWedge(index: i, inner: innerRatio).fill(i == e.selected ? Color.accentColor.opacity(0.28) : Color.clear)
                ClockWedge(index: i, inner: innerRatio).stroke(Color.primary.opacity(0.14), lineWidth: 0.8)
            }
            Circle().stroke(Color.primary.opacity(0.20), lineWidth: 1)
            Circle().fill(Color.primary.opacity(0.08)).frame(width: dead * 2, height: dead * 2)
            Text("取り消し").font(.system(size: 9)).foregroundColor(.secondary)
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) * 45 * Double.pi / 180
                label(i).position(x: R + labelR * CGFloat(sin(a)), y: R - labelR * CGFloat(cos(a)))
            }
        }
        .frame(width: Self.size, height: Self.size)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onEnded { v in
            if let d = ClockLogic.dialPick(x: v.location.x, y: v.location.y, size: Self.size) { e.select(d) }       // クリックの位置 → 方向（試験で確かめる関数）
        })
    }

    @ViewBuilder private func label(_ i: Int) -> some View {
        let s = e.activeProfileSlots[i], on = i == e.selected
        let inherited = (e.selectedAppID != nil && s == nil) ? e.slots[i] : nil
        let title = s?.name ?? inherited?.name ?? ClockLogic.dirNames[i]
        Text(title)
            .font(.system(size: 11, weight: on ? .bold : .medium))
            .foregroundColor(on ? .white : (s == nil ? .secondary : .primary))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(on ? Color.accentColor : (s == nil ? Color.primary.opacity(0.05) : Color.primary.opacity(0.11))))
            .fixedSize()
    }
}

/// 外側の半径に対する inner の割合から外までの、1 方向分（45 度）のくさび
struct ClockWedge: Shape {
    let index: Int
    let inner: CGFloat
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), R = min(rect.width, rect.height) / 2, r = R * inner
        let a0 = Double(index) * 45 - 22.5, a1 = Double(index) * 45 + 22.5
        func pt(_ deg: Double, _ rad: CGFloat) -> CGPoint {
            let a = deg * Double.pi / 180
            return CGPoint(x: c.x + rad * CGFloat(sin(a)), y: c.y - rad * CGFloat(cos(a)))
        }
        var p = Path()
        p.move(to: pt(a0, R))
        for d in stride(from: a0, through: a1, by: 3) { p.addLine(to: pt(d, R)) }
        for d in stride(from: a1, through: a0, by: -3) { p.addLine(to: pt(d, r)) }
        p.closeSubpath()
        return p
    }
}

/// 選んだ方向の操作を決める欄
struct ClockSlotForm: View {
    @ObservedObject var e: ClockEditor
    var body: some View {
        let r = e.check
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(e.dirTitle)の操作").font(.system(size: 13, weight: .semibold))
                Spacer()
                if e.selectedAppID == nil && e.allEmpty { Button("見本を入れる") { e.loadSample() }.controlSize(.small) }
            }
            if e.selectedAppID != nil && e.activeProfileSlots[e.selected] == nil {
                let baseName = e.slots[e.selected]?.name
                Text(baseName.map { "未設定（共通を継承：\($0)）" } ?? "未設定（共通を継承）")
                    .font(.system(size: 11)).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            field("方向") {
                Picker("", selection: Binding(get: { e.selected }, set: { e.select($0) })) {
                    ForEach(0..<8, id: \.self) { Text("\(ClockLogic.dirNames[$0])（\(ClockEditor.clockFaces[$0])）").tag($0) }
                }.labelsHidden().frame(width: 180)
            }
            if e.otherDraftCount > 0 {
                Text("ほかの方向にも、書きかけが \(e.otherDraftCount) 件あります（まだ設定していません。その方向へ戻ると続きから書けます）").font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            field("表示名") { TextField("例：コピー（\(ClockLogic.nameLimit) 文字まで）", text: $e.name).textFieldStyle(.roundedBorder) }
            field("種類") {
                Picker("", selection: $e.kind) {
                    Text("選んでください").tag("")
                    ForEach(ClockLogic.kinds, id: \.self) { Text(ClockLogic.kindTitle($0)).tag($0) }
                }.labelsHidden().frame(width: 180)
            }
            switch e.kind {
            case "key":
                field("キー") {
                    HStack {
                        TextField("cmd+c", text: $e.target).textFieldStyle(.roundedBorder)
                        Menu("定番のキー") {
                            ForEach(Array(ClockLogic.keyPresets.enumerated()), id: \.offset) { _, p in
                                Button("\(p.name)（\(ClockKey.parse(p.chord)?.display ?? "")）") { e.usePreset(p) }
                            }
                        }.fixedSize()                  // 名前（「定番のキー」）が切れない幅にする
                    }
                }
                if let c = ClockKey.parse(e.target) { Text("送るキー：\(c.display)").font(.system(size: 11)).foregroundColor(.secondary) }
                if let d = e.dangerNote { Text("注意：\(d)").font(.system(size: 11)).foregroundColor(.orange) }
            case "app", "folder":
                field(e.kind == "app" ? "アプリ" : "フォルダ") {
                    HStack {
                        TextField(e.kind == "app" ? "/Applications/Safari.app" : "~/Downloads", text: $e.target).textFieldStyle(.roundedBorder)
                        Button("選ぶ…") { e.choosePath() }
                    }
                }
            case "url":
                field("ページ") { TextField("https://example.com/", text: $e.target).textFieldStyle(.roundedBorder) }
            case "script":
                field("コマンド") {
                    CommandTextField(text: $e.target).frame(height: 84)         // 引用符・ダッシュを勝手に曲げない欄（TextEditor は曲げる）
                }
                Text("実行の前に、1 本ずつ全文を見せて確認します。").font(.system(size: 11)).foregroundColor(.secondary)
            case "deskpet":
                field("操作") {
                    Picker("", selection: Binding(
                        get: { ClockLogic.deskpetActionIDs.contains(e.target) ? e.target : "" },
                        set: { e.selectDeskpetAction($0) }
                    )) {
                        Text("選んでください").tag("")
                        ForEach(ClockLogic.deskpetActions, id: \.id) { a in
                            Text("\(a.name)（\(a.detail)）").tag(a.id)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity)
                }
                if !ClockLogic.deskpetActionDetail(e.target).isEmpty {
                    Text("アクセシビリティの許可は不要です。").font(.system(size: 11)).foregroundColor(.secondary)
                }
            default: EmptyView()
            }
            if !e.isBlank, let p = r.problem { Text(p).font(.system(size: 11)).foregroundColor(.red).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 10) {
                Button("この方向に設定") { e.apply() }.disabled(r.entry == nil || !e.dirty)
                Button("この方向を空にする") { e.clear() }.disabled(e.activeProfileSlots[e.selected] == nil)
                Spacer()
            }
            if e.unreadable {                           // 読めない間は、入力欄が最後に読めた内容のまま、ダイヤルは空に見える。ボタンが押せない理由をここに出す
                Text("一覧（clock.json）が読めないので、入力欄は、最後に読めたときの内容です（読めたことが無いときは空です）。変えるまでは「この方向に設定」は押せません。変えて設定すると、この方向だけの一覧になります（元のファイルは、別の名前で残します）。")
                    .font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let m = e.message {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: m.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundColor(m.ok ? .green : .orange)
                    Text(m.text).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: 440, alignment: .leading)
    }

    @ViewBuilder private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title).font(.system(size: 12)).foregroundColor(.secondary).frame(width: 58, alignment: .leading)
            content()
        }
    }
}

/// コマンドを書く欄。SwiftUI の TextEditor は、引用符・ダッシュを勝手に曲げる（" が “ ” に、-- が — に）ので、
/// 文字の置き換えをすべて切った NSTextView を使う（コマンドは、書いたとおりでなければ動かない）
struct CommandTextField: NSViewRepresentable {
    @Binding var text: String

    static func makeTextView() -> NSTextView {
        let tv = NSTextView()
        tv.isRichText = false; tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticDataDetectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textContainerInset = NSSize(width: 4, height: 4)
        tv.isHorizontallyResizable = false; tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        return tv
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
        let tv = Self.makeTextView()
        tv.delegate = context.coordinator; tv.string = text
        scroll.documentView = tv
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? NSTextView, tv.string != text else { return }
        tv.string = text
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CommandTextField
        init(_ p: CommandTextField) { parent = p }
        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? NSTextView else { return }
            parent.text = tv.string
        }
    }
}
