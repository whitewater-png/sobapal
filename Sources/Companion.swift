// コンパニオン：名前・性格・時間帯・長時間作業・なでる／長押しの反応、キャラと台詞の管理窓
import AppKit

// PURE-BEGIN
enum CompanionLogic {
    static let moodNames = ["いつも通り", "おっとり", "元気", "甘えん坊", "しっかり者", "無口"]
    static let moodStyle = [
        "", "ゆっくりやわらかく話す。", "明るく元気に、少し弾んで話す。", "甘えるように、親しげに話す。",
        "てきぱきと頼れる口調で話す。", "とても短く、ひとことだけで答える。"]

    static func mood(_ v: Int) -> Int { (0..<moodNames.count).contains(v) ? v : 0 }

    /// 名前：制御文字を除き 16 文字まで
    static func petName(_ s: String) -> String { Lines.clean(s.components(separatedBy: .newlines).joined(separator: " "), limit: 16) }

    /// {name} を名前に（空なら「わたし」）
    static func fill(_ s: String, name: String) -> String { s.replacingOccurrences(of: "{name}", with: name.isEmpty ? "わたし" : name) }

    static func period(hour: Int) -> String {
        switch hour { case 5..<11: return "morning"; case 11..<17: return "day"; case 17..<22: return "evening"; default: return "night" }
    }

    /// 連続作業 60 分ごとに 1 回だけ。まだ知らせていない節目の番号（無ければ nil）
    /// ※ アプリはもう呼んでいない（案 14 で BreakLogic.decide に置き換え。既定の 60 分が同じ回に言うことは tools/test_assist で確認）。既存の試験のために残してある
    static func longWorkMilestone(elapsedMin: Int, notified: Int) -> Int? {
        let n = elapsedMin / 60
        return n > notified ? n : nil
    }

    /// 反応の台詞（性格別）。event: stroke press play longwork start_morning/day/evening/night
    static func reactions(event: String, mood m: Int) -> [String] {
        let table: [String: [[String]]] = [
            "stroke": [["ふふ、気持ちいいです。", "えへへ。", "ありがとうございます。"],
                       ["ふわぁ…あったかいです。", "のんびりしますね。", "うとうとしちゃいます。"],
                       ["わーい！もっともっと！", "うれしい！", "元気が出ました！"],
                       ["もっとなでて…。", "すりすり、だいすきです。", "ずっとここにいてね。"],
                       ["はい、ありがとうございます。", "なでられると落ち着きます。", "よし、頑張りましょう。"],
                       ["…ん。", "…どうも。", "…ふふ。"]],
            "press": [["あ、じっとしてますね。", "つかまえられました。", "ずっとなでてくれるんですね。"],
                      ["ずーっとなでてくれるんですね…。", "とけちゃいそうです。", "ねむく…なります。"],
                      ["わっ、くすぐったい！", "ぎゅーっ、ですね！", "もう一回！"],
                      ["はなさないでください…。", "ずっとこのままがいいです。", "ぎゅってして。"],
                      ["そろそろ休憩にしませんか？", "しっかり休めそうです。", "ありがとうございます、十分です。"],
                      ["…ずっと？", "…あったかい。", "…ふぅ。"]],
            "play": [["いっしょに遊びましょう！", "ぴょんぴょん！", "遊ぶの、たのしいです。"],
                     ["ゆるりと遊びましょうか。", "ふわふわ、たのしい。", "のんびり遊びます。"],
                     ["遊ぼう遊ぼう！", "それっ、ジャンプ！", "全力で遊びます！"],
                     ["いっしょに遊べてうれしい！", "もっと遊んで！", "かまってくれてありがとう。"],
                     ["少しだけ遊びましょう。", "気分転換も大事ですね。", "遊んだらまた頑張れます。"],
                     ["…ぴょん。", "…あそぶ。", "…たのしい。"]],
            "longwork": [["ずっと作業していますね。ひと息つきませんか？", "そろそろ休憩しましょう。", "目を休めてくださいね。"],
                         ["ずいぶん頑張りましたね…少し休みませんか。", "ゆっくり深呼吸しましょう。", "お茶でもどうですか。"],
                         ["すごい集中力！でも休憩も大事です！", "がんばりすぎです、ひと休み！", "背伸びしましょう！"],
                         ["ずっとお仕事で、さみしかったです…休憩しよ？", "そろそろかまってください。", "ちょっとだけ休もうよ。"],
                         ["作業時間が長くなっています。休憩しましょう。", "水分をとってください。", "姿勢も確認しましょう。"],
                         ["…休憩。", "…休んで。", "…そろそろ。"]],
            "start_morning": [["おはようございます。", "朝ですね、今日もよろしくお願いします。"],
                              ["おはようございます…ふわぁ。", "朝はゆっくり始めましょう。"],
                              ["おはよう！今日もがんばろう！", "朝だ朝だ！"],
                              ["おはよう、会いたかった！", "朝からいっしょでうれしい。"],
                              ["おはようございます。今日の予定を確認しましょう。", "朝です。準備はいいですか。"],
                              ["…おはよう。", "…朝。"]],
            "start_day": [["こんにちは。", "お昼ですね。"],
                          ["こんにちは、のんびりいきましょう。", "お昼ごはんは食べましたか？"],
                          ["こんにちは！元気？", "お昼だ！"],
                          ["こんにちは、来てくれてうれしい。", "待ってました！"],
                          ["こんにちは。午後も頑張りましょう。", "水分補給を忘れずに。"],
                          ["…こんにちは。", "…昼。"]],
            "start_evening": [["こんばんは。", "夕方ですね、お疲れさまです。"],
                              ["夕方ですね…ゆったりしましょう。", "もうすぐ夜ですね。"],
                              ["こんばんは！今日もおつかれさま！", "夕方だ！"],
                              ["おかえりなさい、さみしかった。", "やっと会えた！"],
                              ["こんばんは。今日のまとめをしましょう。", "夕方です。無理せず進めましょう。"],
                              ["…おつかれ。", "…夕方。"]],
            "start_night": [["夜ですね、夜ふかしはほどほどに。", "こんばんは。遅くまでお疲れさまです。"],
                            ["夜ですね…眠くなってきませんか。", "ゆっくり休みましょうね。"],
                            ["夜でも元気！でも早めに寝ようね！", "こんな時間！がんばってますね！"],
                            ["夜はそばにいるね。", "こんな遅くまで…いっしょにいるよ。"],
                            ["夜が更けています。早めに休んでください。", "睡眠も大事な仕事です。"],
                            ["…夜。", "…もう寝て。"]],
        ]
        guard let rows = table[event] else { return [] }
        return rows[mood(m)]
    }
}

/// リョウくん自身が書く台詞（Application Support/deskpet/custom_lines.json）。同梱の台詞より優先して使う
struct CustomLines {
    static let keys: [(key: String, title: String)] = [
        ("click", "クリック"), ("drag", "つかんだとき"), ("idle", "ひとりごと"), ("stroke", "なでたとき"),
        ("press", "長押し"), ("play", "遊び"), ("longwork", "長時間作業"), ("start_morning", "起動（朝）"),
        ("start_day", "起動（昼）"), ("start_evening", "起動（夕方）"), ("start_night", "起動（夜）")]
    static let maxPerKey = 200, maxFileSize = 256_000

    let url: URL?
    private var table: [String: [String]] = [:]

    init(url: URL?) {
        self.url = url
        guard let url, let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= Self.maxFileSize,
              let d = try? Data(contentsOf: url), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        for (k, v) in o where Self.keys.contains(where: { $0.key == k }) {
            if let a = v as? [Any] { table[k] = Self.normalize(a.compactMap { $0 as? String }) }
        }
    }

    static func normalize(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return Array(list.map { Lines.clean($0) }.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(maxPerKey))
    }

    func lines(for key: String) -> [String] { table[key] ?? [] }
    func text(for key: String) -> String { lines(for: key).joined(separator: "\n") }
    mutating func set(_ key: String, fromText t: String) {
        guard Self.keys.contains(where: { $0.key == key }) else { return }
        table[key] = Self.normalize(t.components(separatedBy: .newlines))
    }

    @discardableResult
    func save() -> Bool {
        guard let url else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONSerialization.data(withJSONObject: table, options: [.prettyPrinted, .sortedKeys]) else { return false }
        return (try? d.write(to: url, options: .atomic)) != nil
    }
}
// PURE-END

final class Companion: NSObject {
    weak var app: App?
    private var custom: CustomLines
    private var timer: Timer?
    private var workStart = Date(), lastActive = Date(), breakState = BreakLogic.State(), breakKept = BreakLogic.Kept()
    /// 連続作業を数え直した回数（席を離れて idle > 600 のたびに増える）と、預かりの印（P1・P3）。確認用に時計を差し替えられる
    private var workEpoch = 0, keptStamp = BreakLogic.Stamp(day: "", epoch: 0)
    var nowProvider: () -> Date = { Date() }
    private var stamp: BreakLogic.Stamp { BreakLogic.Stamp(day: BreakLogic.dayKey(nowProvider()), epoch: workEpoch) }
    private var strokes: [Date] = []
    private var last: Date = .distantPast
    private var window: NSWindow?
    private var picker: NSPopUpButton?, imageView: NSImageView?, linePicker: NSPopUpButton?, linesText: NSTextView?
    private var nameField: NSTextField?, moodPop: NSPopUpButton?, notice: NSTextField?

    static var customURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deskpet/custom_lines.json")
    }

    init(app: App) { self.app = app; custom = CustomLines(url: Self.customURL); super.init() }

    private var name: String { CompanionLogic.petName(app?.defaults.string(forKey: "petName") ?? "") }
    private var mood: Int { CompanionLogic.mood(app?.defaults.integer(forKey: "petMood") ?? 0) }

    /// 自分の台詞があればそれ、なければ性格別の組み込み台詞
    private func pickLine(_ key: String, builtin: String? = nil) -> String? {
        let mine = custom.lines(for: key)
        if let m = mine.randomElement() { return CompanionLogic.fill(m, name: name) }
        return CompanionLogic.reactions(event: builtin ?? key, mood: mood).randomElement().map { CompanionLogic.fill($0, name: name) }
    }

    private func say(_ t: String?, hold: TimeInterval = 5, valid: (() -> Bool)? = nil) { if let t { app?.speak(t, hold: hold, valid: valid) } }

    // MARK: 公開 API
    var preview: NSImage? { app?.shelf.previewImage(for: app?.shelf.chosenName ?? "") }

    func start() {
        timer?.invalidate()
        workStart = Date(); lastActive = Date(); breakState = BreakLogic.State(); workEpoch += 1
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    /// click/idle/start/drag のカスタム台詞。nil なら既存の台詞へ
    func greet(_ event: String) -> String? {
        switch event {
        case "start":
            let p = CompanionLogic.period(hour: Calendar.current.component(.hour, from: Date()))
            if let m = custom.lines(for: "start_" + p).randomElement() { return CompanionLogic.fill(m, name: name) }
            // 性格が「いつも通り」でなければ性格別の挨拶、それ以外は既存の挨拶
            return mood == 0 ? nil : pickLine("start_" + p)
        case "click", "idle", "drag":
            if let m = custom.lines(for: event).randomElement() { return CompanionLogic.fill(m, name: name) }
            return nil
        default: return nil
        }
    }

    /// なでた：反応して、短時間に続けてなでられたら遊びへ
    func stroke() {
        guard let app else { return }
        let now = Date()
        strokes = strokes.filter { now.timeIntervalSince($0) < 20 } + [now]
        guard now.timeIntervalSince(last) > 2.5 else { return }
        last = now
        app.fx.stroked(count: strokes.count)                   // 案 21：ハート（20 秒のうちの何回目か）
        app.bond.add(.stroke)                                  // 案 28：なでる +1
        if strokes.count >= 5 {
            strokes.removeAll()
            app.scene.play(.jumping, loops: 2)
            say(pickLine("play"))
        } else {
            app.scene.play(.waving, loops: 1)
            say(pickLine("stroke"))
        }
    }

    /// 長押し
    func press() {
        guard let app else { return }
        last = Date()
        app.scene.play(.waiting, loops: 2)
        app.faces.play(.startled)                              // 案 30：びっくり（長押し）
        say(pickLine("press"), hold: 6)
    }

    // MARK: 長時間作業（ユーザー操作が続いている時間を数える）
    private func tick() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let now = Date()
        if idle > 600 { workRestarted(at: now) } else { lastActive = now }
        breakCheck(idle: idle, elapsedMin: Int(now.timeIntervalSince(workStart) / 60))
    }

    /// 席を離れて（idle > 600）連続作業を数え直す。預かっている声かけは古くなるので、出す直前に捨てられる（P3）。確認用にも呼べる
    func workRestarted(at now: Date) {
        workStart = now; breakState = BreakLogic.State(); workEpoch += 1
    }

    /// 連続作業の分数に応じた声かけ（tick から。確認用に切り出してある）
    func breakCheck(idle: Double, elapsedMin min: Int) {
        guard idle < 120, let app else { return }
        // 間隔・目の休憩は設定（案 14）。節目は言わなくても進める（あとでまとめて言わない）
        let r = BreakLogic.decide(elapsedMin: min, state: breakState, interval: app.breakMinutes, eye: app.eyeBreakOn)
        breakState = r.state
        // 日が変わった・連続作業が数え直された：前の預かりは出す直前に捨てられるので、「預けた」印も戻す（新しい節目を預けられるように）
        let cur = stamp
        if cur != keptStamp { breakKept = BreakLogic.Kept(); keptStamp = cur }
        // 邪魔しないモード中・隠れている間は、捨てずに預かる（app.speak → quiet.keep / mo.keep）。終わったあと 1 回だけ出る（S1）
        let g = BreakLogic.route(action: r.action, mutedToday: app.breakMutedToday, held: app.quiet.holding || app.mo.concealed, kept: breakKept)
        breakKept = g.kept
        guard g.route != .drop else { return }
        // 預かるものは、出す直前に今の状態で出してよいか確かめ直す（預けたあとに「今日はもう休憩を言わない」・目の休憩オフ・日またぎ・席を離れた、なら捨てる。P1・P3）
        let action = r.action
        let valid: (() -> Bool)? = g.route == .keep ? { [weak self] in
            guard let self, let app = self.app else { return false }
            return BreakLogic.stillValid(action: action, kept: cur, now: self.stamp, mutedToday: app.breakMutedToday, eyeOn: app.eyeBreakOn)
        } : nil
        switch r.action {
        case .rest:
            let msg = pickLine("longwork")
            if g.route == .now && app.meltypeBridge.isWritingFlow {
                if let msg { app.meltypeBridge.deferBreakCare(message: msg) }
            } else {
                if g.route == .now { app.scene.play(.waving, loops: 1) }
                say(msg, hold: 8, valid: valid)
            }
        case .eye:
            let msg = app.line("eye_break", "20 秒だけ、遠くを見ませんか。")
            if g.route == .now && app.meltypeBridge.isWritingFlow {
                app.meltypeBridge.deferBreakCare(message: msg)
            } else {
                say(msg, hold: 8, valid: valid)
            }
        case .none: break
        }
    }

    // MARK: 管理窓（キャラ・台詞）
    func manage() {
        guard let app else { return }
        if let w = window { NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil); refreshChars(); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 470), styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = "キャラと台詞"; w.isReleasedWhenClosed = false; w.center()
        let v = w.contentView!
        func label(_ s: String, _ x: CGFloat, _ y: CGFloat, _ wd: CGFloat = 300) -> NSTextField {
            let l = NSTextField(labelWithString: s); l.frame = NSRect(x: x, y: y, width: wd, height: 16)
            l.font = .systemFont(ofSize: 11); l.textColor = .secondaryLabelColor; v.addSubview(l); return l
        }
        _ = label("キャラ（実際のシートの先頭コマを表示）", 16, 446, 320)
        let iv = NSImageView(frame: NSRect(x: 16, y: 300, width: 148, height: 140)); iv.imageScaling = .scaleProportionallyUpOrDown
        iv.wantsLayer = true; iv.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor; iv.layer?.cornerRadius = 8
        v.addSubview(iv); imageView = iv
        let pk = NSPopUpButton(frame: NSRect(x: 176, y: 412, width: 200, height: 24), pullsDown: false)
        pk.target = self; pk.action = #selector(charPicked); v.addSubview(pk); picker = pk
        func btn(_ t: String, _ x: CGFloat, _ y: CGFloat, _ wd: CGFloat, _ a: Selector) {
            let b = NSButton(title: t, target: self, action: a); b.frame = NSRect(x: x, y: y, width: wd, height: 26)
            b.bezelStyle = .rounded; v.addSubview(b)
        }
        btn("このキャラにする", 176, 378, 130, #selector(applyChar))
        btn("絵を追加…", 312, 378, 90, #selector(importChar))
        btn("フォルダ", 408, 378, 70, #selector(openFolder))
        _ = label("名前", 176, 352, 40)
        let nf = NSTextField(frame: NSRect(x: 216, y: 346, width: 120, height: 22)); nf.stringValue = name; v.addSubview(nf); nameField = nf
        _ = label("性格", 344, 352, 30)
        let mp = NSPopUpButton(frame: NSRect(x: 374, y: 344, width: 130, height: 24), pullsDown: false)
        mp.addItems(withTitles: CompanionLogic.moodNames); mp.selectItem(at: mood); v.addSubview(mp); moodPop = mp
        btn("名前と性格を保存", 176, 312, 150, #selector(saveProfile))

        _ = label("台詞の編集（1 行に 1 つ・60 文字まで・{name} は名前に変わります）", 16, 280, 480)
        let lp = NSPopUpButton(frame: NSRect(x: 16, y: 250, width: 180, height: 24), pullsDown: false)
        lp.addItems(withTitles: CustomLines.keys.map { $0.title }); lp.target = self; lp.action = #selector(lineKeyChanged)
        v.addSubview(lp); linePicker = lp
        let sc = NSScrollView(frame: NSRect(x: 16, y: 60, width: 488, height: 184)); sc.hasVerticalScroller = true; sc.borderType = .bezelBorder
        let tv = NSTextView(frame: sc.bounds); tv.isRichText = false; tv.font = .systemFont(ofSize: 13)
        tv.autoresizingMask = [.width]; tv.isVerticallyResizable = true; tv.textContainer?.widthTracksTextView = true
        sc.documentView = tv; v.addSubview(sc); linesText = tv
        btn("この台詞を保存", 16, 26, 130, #selector(saveLines))
        btn("組み込みに戻す", 152, 26, 110, #selector(resetLines))
        let n = label("", 270, 31, 240); notice = n
        window = w
        NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSWindow.willCloseNotification, object: w)
        refreshChars(); lineKeyChanged()
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
        _ = app
    }

    @objc private func closed() {
        if let w = window { NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: w) }
        window = nil
    }

    private func note(_ s: String) { notice?.stringValue = s }

    private func refreshChars() {
        guard let shelf = app?.shelf, let pk = picker else { return }
        pk.removeAllItems()
        pk.addItem(withTitle: "いつもの"); pk.lastItem?.representedObject = ""
        for f in shelf.fileNames() { pk.addItem(withTitle: CharacterNames.title(f)); pk.lastItem?.representedObject = f }
        let cur = shelf.chosenName ?? ""
        if let i = pk.itemArray.firstIndex(where: { ($0.representedObject as? String) == cur }) { pk.selectItem(at: i) }
        charPicked()
    }
    private var selectedChar: String { (picker?.selectedItem?.representedObject as? String) ?? "" }

    @objc private func charPicked() {
        guard let shelf = app?.shelf else { return }
        let img = shelf.previewImage(for: selectedChar, height: 140)
        imageView?.image = img
        note(img == nil ? "この絵は読めません" : "")
    }
    @objc private func applyChar() {
        guard let app else { return }
        if app.shelf.select(selectedChar) {
            app.scene.play(.jumping, loops: 1); say(app.line("character_changed", "着替えました。")); note("切り替えました")
        } else { note("この絵は使えませんでした") }
    }
    @objc private func importChar() {
        guard let app else { return }
        let p = NSOpenPanel(); p.allowedContentTypes = [.png, .webP]; p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let u = p.url else { return }
        if let n = app.shelf.importFile(u) { refreshChars(); picker?.selectItem(withTitle: CharacterNames.title(n)); charPicked(); note("追加しました") }
        else { note("追加できません（形式・大きさ・同名の有無）") }
    }
    @objc private func openFolder() {
        let f = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("deskpet/characters", isDirectory: true)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        NSWorkspace.shared.open(f)
    }
    @objc private func saveProfile() {
        guard let app else { return }
        app.defaults.set(CompanionLogic.petName(nameField?.stringValue ?? ""), forKey: "petName")
        app.defaults.set(moodPop?.indexOfSelectedItem ?? 0, forKey: "petMood")
        NotificationCenter.default.post(name: Notification.Name("DeskpetPreferences"), object: nil)
        note("名前と性格を保存しました")
    }
    private var editKey: String { CustomLines.keys[max(0, linePicker?.indexOfSelectedItem ?? 0)].key }
    @objc private func lineKeyChanged() { linesText?.string = custom.text(for: editKey); note("") }
    @objc private func saveLines() {
        custom.set(editKey, fromText: linesText?.string ?? "")
        linesText?.string = custom.text(for: editKey)
        note(custom.save() ? "保存しました（\(custom.lines(for: editKey).count) 件）" : "保存できませんでした")
    }
    @objc private func resetLines() { custom.set(editKey, fromText: ""); linesText?.string = ""; note(custom.save() ? "空にしました（組み込みの台詞を使います）" : "保存できませんでした") }
}
