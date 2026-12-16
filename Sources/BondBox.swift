// 案 28 一緒にいた日数となかよし度（画面側）。数え方・段階・記念日の決まりは Bond.swift（PURE）にある。
// 下がらない・責めない。画面共有中・邪魔しないモード中は記念日を言わず、その日のうちに言い直す
import AppKit

final class BondBox: NSObject {
    weak var app: App?
    init(app: App) { self.app = app; super.init() }

    private var defaults: UserDefaults { app?.defaults ?? .standard }
    private func load() -> BondData { BondStore.load(defaults) }
    private var today: String { BondLogic.dayKey(Date()) }

    /// 起動時（確認用アプリでも呼ばれる）。最初の日を決めて保存し、その日はじめての +1 をもらう
    func start() {
        var d = load()
        _ = BondLogic.award(&d, .daily, today: today)
        BondStore.save(d, defaults)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.celebrateWhenFree() }
    }

    /// なでた・AI と話せた・ポモドーロをやり切った（Companion / Chat / Stats から 1 行で呼ばれる）
    func add(_ reason: BondLogic.Reason) {
        let before = load()
        var d = before
        let r = BondLogic.award(&d, reason, today: today)
        if d != before { BondStore.save(d, defaults) }
        if r.levelUp { levelUp() }
    }

    /// 1 分おき（Stats の tick から）：日付が変わっていたら +1、記念日・誕生日を見る
    func tick() {
        add(.daily)
        celebrateWhenFree()
    }

    /// 吹き出しが出ている間は、記念日・誕生日を次の tick（1 分後）に回す。起動直後の朝のひとこと（14 秒）などを上書きして、読めないまま消さないため（S3）。
    /// 言った印は付けないので、その日のうちに言い直す
    @discardableResult
    func celebrateWhenFree() -> Bool {
        if app?.bubble.showing == true { return false }
        return celebrate()
    }

    /// 跳ねてよい場面か（ドラッグ中・「じっとしている」・視差効果を減らす・省エネ中は跳ねず、言葉だけ）
    private var mayJump: Bool {
        guard let app else { return false }
        return !app.view.dragging && !app.mo.reduced && !app.mo.eco
    }

    private var levelUpPending = false
    /// 反応の吹き出しが消えるのを待つ上限（秒）。確認用に短くできる（F5：出しっぱなしの吹き出しでも、上限で言う）
    var levelUpMaxWait = 40.0

    /// 段階が上がった。なでた・話した・ポモドーロの反応（吹き出しと動き）の直後に呼ばれるので、
    /// すぐ言うと反応に上書きされて見えない。反応の吹き出しと動きが終わるまで待ってから、跳ねて言う（最大 levelUpMaxWait 秒。それでも出ていたら言葉だけ）。
    /// 待っている間にもう一度来ても、予約は 1 つ（同じ文を 2 回言わない）
    func levelUp() {
        guard !levelUpPending else { return }
        levelUpPending = true
        waitThenLevelUp(since: Date())
    }

    private func waitThenLevelUp(since: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, let app = self.app, app.scene != nil else { self?.levelUpPending = false; return }
            let waited = Date().timeIntervalSince(since)
            let reacting = app.bubble.showing || app.bubble.locked            // 反応の吹き出しが出ている間（動きは吹き出しより先に終わる）
            if reacting && waited < self.levelUpMaxWait { self.waitThenLevelUp(since: since); return }
            self.levelUpPending = false
            if !reacting && self.mayJump { app.scene.play(.jumping, loops: 2) }
            app.speak(app.line("bond_up", "もっとなかよくなれた気がします。"), hold: 7)
        }
    }

    /// 確認用：実際には立てにくい「黙る理由」を立てる（"quiet"・"asleep"・"chat"）。ふだんは空
    var forcedHolds: Set<String> = []

    /// いま言ってよい場面か（黙る場面では言わず、あとの tick で言い直す。日が変われば言わない）
    var canSpeakNow: Bool {
        guard let app, app.scene != nil, !app.petHidden else { return false }
        let quiet = app.quiet.holding || forcedHolds.contains("quiet")
        let asleep = app.away.asleep || forcedHolds.contains("asleep")
        let talking = app.chat.busy || forcedHolds.contains("chat")
        return !quiet && !app.mo.sharing && !app.mo.concealed && !asleep && !talking
    }

    /// 今日の記念日・誕生日を、まだ言っていなければ 1 つ言う
    @discardableResult
    func celebrate() -> Bool {
        guard let app, canSpeakNow else { return false }
        var d = load()
        guard let key = BondLogic.due(d, today: today).first else { return false }
        BondLogic.markSaid(&d, key)
        BondStore.save(d, defaults)
        app.faces.play(.shy)                                    // 案 30：照れ（誕生日・記念日）
        if mayJump { app.scene.play(.jumping, loops: 2) }
        if key.hasPrefix("b") {
            app.speak(app.line("birthday", "お誕生日おめでとうございます。"), hold: 10)
        } else if let n = Int(key.dropFirst()) {
            app.speak(BondLogic.anniversaryText(days: n, template: app.line("bond_days", "いっしょに {n} 日目です。いつもありがとうございます。")), hold: 10)
        }
        return true
    }

    /// ひとりごとの代わりに、なかよしの台詞を言う（段階が上がるほど少しだけ増える）。言ったら true
    func murmur() -> Bool {
        guard let app else { return false }
        let stage = BondLogic.stage(load().points)
        guard stage >= 1, Double.random(in: 0..<1) < BondLogic.murmurChance(stage: stage), canSpeakNow else { return false }
        let k = Int.random(in: 1...stage)                       // 段階が上がるほど、使える台詞が増える
        let text = app.line("bond_\(k)", BondLogic.defaultLines(stage: k).randomElement() ?? "")
        guard !text.isEmpty else { return false }
        app.bubble.say(text, near: app.petFrame)
        return true
    }

    /// メニューの 1 行（押せない行）
    var menuLine: String { BondLogic.menuLine(load(), today: today) }
}
