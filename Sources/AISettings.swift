// AI の設定画面。Studio の Card / Row を使い、AIHub（親）の下書きを編集する。
// 確認ダイアログ・鍵の入力・保存の実処理は AIHub 側。ここは表示と操作の受け渡しだけ。
import SwiftUI
import Combine

enum AISettingsLogic {
    enum Budget { case off, ok, warn, over }
    enum KeyMode { case required, optional, localOnly }
    enum Act { case fetch, test, save, create, delete, editKey, removeKey, clearHistory, provider(AIProvider) }

    static func budgetState(budget: Double, spend: Double) -> Budget {
        guard budget > 0 else { return .off }
        let r = spend / budget
        return r >= 1 ? .over : r >= 0.8 ? .warn : .ok
    }
    static func ratio(budget: Double, spend: Double) -> Double { budget > 0 ? min(1, max(0, spend / budget)) : 0 }
    /// 空欄 → .some(nil)（未設定）、数値 → .some(値)、不正 → nil（入力を反映しない）
    static func parseRate(_ s: String) -> Double?? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return .some(nil) }
        guard let v = Double(t), v >= 0, v <= 1_000_000 else { return nil }
        return .some(v)
    }
    static func rateText(_ v: Double?) -> String { v.map { String($0) } ?? "" }
    static func clampPersona(_ s: String) -> String { s.count > 500 ? String(s.prefix(500)) : s }
    static func isHTTPS(_ base: String) -> Bool { base.lowercased().hasPrefix("https://") }
    static func keyMode(_ p: AIProfile) -> KeyMode {
        if p.provider.requiresKey { return .required }
        return isHTTPS(p.base) ? .optional : .localOnly
    }
    static func canSend(_ p: AIProfile) -> Bool { (!p.provider.requiresKey && !p.useKey && AIProfile.local(URL(string:p.base)?.host ?? "")) || !p.model.trimmingCharacters(in: .whitespaces).isEmpty }
    static func money(_ v: Double) -> String { String(format: "$%.2f", v) }

    // 思考（reasoning）。nil = モデル任せ（何も送らない）
    enum Thinking: String, CaseIterable {
        case auto, on, off
        var title: String { switch self { case .auto: return "モデルに任せる"; case .on: return "思考する"; case .off: return "思考しない" } }
    }
    static func thinking(_ p: AIProfile) -> Thinking { p.thinking == true ? .on : p.thinking == false ? .off : .auto }
    static func setThinking(_ m: Thinking, _ p: inout AIProfile) {
        switch m {
        case .auto: p.thinking = nil; p.reasoningBudget = nil
        case .off: p.thinking = false; p.reasoningBudget = nil
        case .on:
            p.thinking = true
            let b = p.reasoningBudget ?? 1024
            p.reasoningBudget = b
            p.maxTokens = min(p.provider.maxTokensLimit, max(p.maxTokens, b + 1024))   // 返事の分の余裕
            if b + 64 > p.maxTokens { p.reasoningBudget = max(64, p.maxTokens - 64) }
        }
    }
    static func setMaxTokens(_ v: Int, _ p: inout AIProfile) {
        p.maxTokens = min(max(v, p.thinking == true ? 128 : 64), p.provider.maxTokensLimit)   // 思考オンは予算 64 + 余裕 64
        if p.thinking == true, let b = p.reasoningBudget, b + 64 > p.maxTokens { p.reasoningBudget = max(64, p.maxTokens - 64) }
    }
    static func setBudget(_ v: Int, _ p: inout AIProfile) { p.reasoningBudget = min(max(v, 64), max(64, p.maxTokens - 64)) }
    /// メニューに並べるトークン数（上限以下 + いまの値）
    static func tokenChoices(upTo limit: Int, current: Int) -> [Int] {
        Array(Set([256, 512, 1024, 2048, 4096, 8192, 16384].filter { $0 <= limit } + [current])).sorted()
    }

    static func apply(_ a: Act, _ hub: AIHub) {
        switch a {
        case .fetch: hub.fetchModels()
        case .test: hub.test()
        case .save: hub.save()
        case .create: hub.create()
        case .delete: hub.deleteProfile()
        case .editKey: hub.editKey()
        case .removeKey: hub.removeKey()
        case .clearHistory: hub.clearHistory()
        case .provider(let p): hub.changeProvider(p)
        }
    }
}

/// 表示専用の入力途中の文字（"0." のような途中入力を保つ）
final class AISettingsUI: ObservableObject {
    @Published var inText = ""
    @Published var outText = ""
    @Published var budgetText = ""
}

struct AISettings: View {
    @ObservedObject var hub: AIHub
    @StateObject private var ui = AISettingsUI()

    private func d<T>(_ kp: WritableKeyPath<AIProfile, T>) -> Binding<T> {
        Binding(get: { hub.draft[keyPath: kp] }, set: { hub.draft[keyPath: kp] = $0 })
    }
    private var others: [AIProfile] { hub.profiles.filter { $0.id != hub.draft.id } }
    private var mode: AISettingsLogic.KeyMode { AISettingsLogic.keyMode(hub.draft) }
    private var isActive: Bool { hub.draft.id == hub.activeID && hub.profiles.contains(hub.draft) }
    private var numbersValid:Bool {
        AISettingsLogic.parseRate(ui.inText) != nil && AISettingsLogic.parseRate(ui.outText) != nil &&
        (ui.budgetText.isEmpty || (Double(ui.budgetText).map { $0.isFinite && $0 >= 0 } ?? false))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            profileCard
            connectionCard
            actionBar
            keyCard
            toneCard
            if hub.draft.provider.supportsThinking { thinkingCard }
            costCard
            budgetCard
            Button("変更を保存") { hub.save() }.disabled(hub.busy || !numbersValid)
            if !numbersValid { Text("予算と単価は 0 以上の半角数字で入力してください。").foregroundColor(.orange) }
            if !hub.status.isEmpty { Text(hub.status).font(.caption).foregroundColor(.secondary) }
        }
        .disabled(hub.busy)
        .onReceive(hub.$draft) { syncTexts($0) }
        .onAppear { ui.budgetText = hub.budget > 0 ? String(hub.budget) : "" }
    }

    private func syncTexts(_ p: AIProfile) {
        if AISettingsLogic.parseRate(ui.inText) != .some(p.inputRate) { ui.inText = AISettingsLogic.rateText(p.inputRate) }
        if AISettingsLogic.parseRate(ui.outText) != .some(p.outputRate) { ui.outText = AISettingsLogic.rateText(p.outputRate) }
    }

    // MARK: 1 プロファイル
    private var profileCard: some View {
        Card("AI の接続先", footer: "ここで選んだものは編集用です。「この設定で保存」を押すと、会話に使われるようになります。") {
            Row(title: "編集する設定", detail: isActive ? "いま会話に使っています" : "まだ会話には使われていません") {
                Menu {
                    ForEach(hub.profiles) { p in
                        Button((p.id == hub.activeID ? "✓ " : "") + p.name) { hub.select(p.id) }
                    }
                } label: { Text(hub.draft.name.isEmpty ? "（名前なし）" : hub.draft.name) }
                .frame(width: 200)
            }
            Row(title: "名前", detail: "一覧に出る呼び名です") {
                TextField("例：ローカル", text: d(\.name)).textFieldStyle(.roundedBorder).frame(width: 200)
            }
            Row(title: "設定を追加・削除", detail: "削除するときは確認が出ます", last: true) {
                HStack(spacing: 8) {
                    Button("新しく作る") { AISettingsLogic.apply(.create, hub) }
                    Button("この設定を削除…") { AISettingsLogic.apply(.delete, hub) }.disabled(hub.profiles.count <= 1)
                }
            }
        }
    }

    // MARK: 2 接続
    private var connectionCard: some View {
        Card("接続とモデル", footer: AISettingsLogic.canSend(hub.draft) ? "送信先は保存した設定です。代替先を許可した場合は、そこにも今回の入力が送られることがあります。" : "クラウドのモデルが空のままでも保存はできますが、モデルを選ぶまで会話は送れません。") {
            Row(title: "サービス", detail: "選ぶと接続先が自動で入ります") {
                Menu {
                    ForEach(AIProvider.allCases, id: \.self) { p in Button(p.title) { AISettingsLogic.apply(.provider(p), hub) } }
                } label: { Text(hub.draft.provider.title) }
                .frame(width: 200)
            }
            Row(title: "接続先の URL", detail: hub.draft.provider.editable ? "末尾の / は付けません。HTTP は自分の PC や社内ネットワークだけ使えます" : "このサービスでは変更できません") {
                if hub.draft.provider.editable {
                    TextField("http://127.0.0.1:1234/v1", text: Binding(get: { hub.draft.base }, set: { hub.changeBase($0) })).textFieldStyle(.roundedBorder).frame(width: 260)
                } else {
                    Text(hub.draft.base).font(.system(size: 11)).foregroundColor(.secondary).lineLimit(2).multilineTextAlignment(.trailing).frame(width: 260, alignment: .trailing)
                }
            }
            Row(title: "モデル", detail: hub.models.isEmpty ? "「一覧を取得」で選べます。直接入力もできます" : "\(hub.models.count) 件から選べます") {
                HStack(spacing: 6) {
                    TextField(AISettingsLogic.canSend(hub.draft) ? "ローカルは自動選択可" : "モデルを選択", text: Binding(get: { hub.draft.model }, set: { hub.changeModel($0) })).textFieldStyle(.roundedBorder).frame(width: 190)
                    Menu {
                        ForEach(hub.models, id: \.id) { m in Button(m.id) { hub.changeModel(m.id) } }
                    } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).frame(width: 28).disabled(hub.models.isEmpty).help("取得したモデルから選ぶ")
                }
            }
            Row(title: "モデル一覧と接続確認", detail: "どちらも通信は 1 回だけ。会話は送りません", last: true) {
                HStack(spacing: 8) {
                    Button("一覧を取得") { AISettingsLogic.apply(.fetch, hub) }
                    Button("接続を確認") { AISettingsLogic.apply(.test, hub) }
                }.disabled(hub.busy)
            }
        }
    }

    // MARK: 3 キー
    private var keyCard: some View {
        let footer: String
        switch mode {
        case .required: footer = "まず接続先を保存してからキーを入力してください。キーは Mac のキーチェーンに保存します。"
        case .optional: footer = "鍵が必要な接続先のときだけ使います。鍵を送るのは HTTPS の接続先だけです。"
        case .localOnly: footer = "HTTP の接続先には鍵を送りません。鍵を使うには HTTPS の URL にしてください。"
        }
        return Card("API キー", footer: footer) {
            if mode == .optional {
                Row(title: "鍵を使って接続する", detail: "必要な接続先だけオンにします") {
                    Toggle("", isOn: d(\.useKey)).labelsHidden().toggleStyle(.switch)
                }
            }
            Row(title: "登録の状態", detail: nil, last: mode == .localOnly) {
                HStack(spacing: 6) {
                    Circle().fill(hub.keySaved ? Color.green : Color.orange).frame(width: 8, height: 8)
                    Text(hub.keySaved ? "登録済み" : (mode == .required ? "未登録（必須）" : "未登録")).font(.system(size: 12)).foregroundColor(.secondary)
                }
            }
            if mode != .localOnly {
                Row(title: "キーの操作", detail: "この設定の接続先に対するキーです", last: true) {
                    HStack(spacing: 8) {
                        Button(hub.keySaved ? "キーを入れ替える…" : "キーを入力…") { AISettingsLogic.apply(.editKey, hub) }
                        Button("キーを削除…") { AISettingsLogic.apply(.removeKey, hub) }.disabled(!hub.keySaved)
                    }
                }
            }
        }
    }

    // MARK: 4 口調・パラメータ
    private var toneCard: some View {
        Card("返事のしかた", footer: "口調は、会話のたびに AI へ伝えられます。履歴を 0 にすると、前の会話を送りません。") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("口調・性格").font(.system(size: 13))
                    Spacer()
                    Text("\(hub.draft.persona.count) / 500 文字").font(.system(size: 11).monospacedDigit()).foregroundColor(hub.draft.persona.count >= 500 ? .orange : .secondary)
                }
                TextEditor(text: Binding(get: { hub.draft.persona }, set: { hub.draft.persona = AISettingsLogic.clampPersona($0) }))
                    .font(.system(size: 12)).frame(height: 72)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3), lineWidth: 0.5))
                if hub.draft.persona.isEmpty { Text("例：やさしい口調で、短く答える").font(.system(size: 11)).foregroundColor(.secondary) }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            Rectangle().fill(Color.secondary.opacity(0.15)).frame(height: 0.5).padding(.leading, 14)
            Row(title: "このキャラ専用の口調", detail: "空欄なら上の口調。絵を替えると会話履歴はリセットされます") {
                TextField("例：敬語で元気に", text:Binding(get:{hub.draft.characterStyles?[hub.currentCharacter] ?? ""},set:{hub.setCharacterStyle($0,for:hub.currentCharacter)})).frame(width:195)
            }
            Row(title: "ゆらぎ（温度）", detail: "低いと落ち着いた返事、高いと自由な返事") {
                HStack(spacing: 8) {
                    Slider(value: d(\.temperature), in: 0...1, step: 0.05).frame(width: 150)
                    Text(String(format: "%.2f", hub.draft.temperature)).font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary).frame(width: 40, alignment: .trailing)
                }
            }
            Row(title: "返事の長さの上限", detail: "64〜\(hub.draft.provider.maxTokensLimit) トークン") {
                HStack(spacing: 6) {
                    Text("\(hub.draft.maxTokens)").font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary)
                    if hub.draft.provider.maxTokensLimit > 4096 {
                        Menu {
                            ForEach(AISettingsLogic.tokenChoices(upTo: hub.draft.provider.maxTokensLimit, current: hub.draft.maxTokens), id: \.self) { n in
                                Button("\(n)") { edit { AISettingsLogic.setMaxTokens(n, &$0) } }
                            }
                        } label: { Image(systemName: "list.bullet") }.menuStyle(.borderlessButton).frame(width: 28).help("上限を選ぶ")
                    } else {
                        Stepper("", value: d(\.maxTokens), in: 64...hub.draft.provider.maxTokensLimit, step: 64).labelsHidden()
                    }
                }
            }
            Row(title: "覚えておく会話", detail: "直近のやりとりを何往復ぶん送るか", last: true) {
                HStack(spacing: 6) {
                    Text("\(hub.draft.history) 往復").font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary)
                    Stepper("", value: d(\.history), in: 0...10).labelsHidden()
                    Button("会話を忘れる…") { AISettingsLogic.apply(.clearHistory, hub) }
                }
            }
        }
    }

    // MARK: 4b 思考（NVIDIA NIM など対応する接続先だけ）
    private func edit(_ f: (inout AIProfile) -> Void) { var x = hub.draft; f(&x); hub.draft = x }
    private var thinkingCard: some View {
        let on = hub.draft.thinking == true
        return Card("思考（reasoning）", footer: "思考すると答えが良くなることがありますが、返事までの待ち時間（数十秒かかることも）と使うトークンが増えます。思考の中身は表示せず、最終の返事だけを使います。「モデルに任せる」では思考の指定を送りません。") {
            Row(title: "思考モード", detail: "モデルによっては対応していません。エラーが出たら「任せる」に戻してください") {
                Picker("", selection: Binding(get: { AISettingsLogic.thinking(hub.draft) }, set: { m in edit { AISettingsLogic.setThinking(m, &$0) } })) {
                    ForEach(AISettingsLogic.Thinking.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 200)
            }
            Row(title: "思考の予算", detail: on ? "思考に使えるトークン数。返事の長さの上限より小さくします" : "「思考する」のときだけ使います", last: true) {
                HStack(spacing: 6) {
                    Text(on ? "\(hub.draft.reasoningBudget ?? 1024)" : "—").font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary)
                    Menu {
                        ForEach(AISettingsLogic.tokenChoices(upTo: max(64, hub.draft.maxTokens - 64), current: hub.draft.reasoningBudget ?? 1024), id: \.self) { n in
                            Button("\(n)") { edit { AISettingsLogic.setBudget(n, &$0) } }
                        }
                    } label: { Image(systemName: "list.bullet") }.menuStyle(.borderlessButton).frame(width: 28).disabled(!on).help("予算を選ぶ")
                }
            }
        }
    }

    // MARK: 5 料金・代替先
    private var costCard: some View {
        Card("料金と代わりの接続先", footer: "料金は 100 万トークンあたりの米ドルです。モデル一覧から選ぶと自動で入ることがあります。代替先は混雑・一時停止（429、502、503、504）の場合に1回だけ使います。") {
            Row(title: "入力の料金", detail: "空欄なら不明として数えます") {
                TextField("不明", text: Binding(get: { ui.inText }, set: { ui.inText = $0; if let v = AISettingsLogic.parseRate($0) { hub.draft.inputRate = v } }))
                    .textFieldStyle(.roundedBorder).frame(width: 100).multilineTextAlignment(.trailing)
            }
            Row(title: "出力の料金", detail: nil) {
                TextField("不明", text: Binding(get: { ui.outText }, set: { ui.outText = $0; if let v = AISettingsLogic.parseRate($0) { hub.draft.outputRate = v } }))
                    .textFieldStyle(.roundedBorder).frame(width: 100).multilineTextAlignment(.trailing)
            }
            Row(title: "代わりの接続先", detail: "自動では選ばれません。送信先が変わる設定は、保存時に外れることがあります", last: true) {
                Menu {
                    Button("使わない") { hub.draft.fallback = nil }
                    ForEach(others) { p in Button(p.name) { hub.draft.fallback = p.id } }
                } label: { Text(others.first(where: { $0.id == hub.draft.fallback })?.name ?? "使わない") }
                .frame(width: 200).disabled(others.isEmpty)
            }
        }
    }

    // MARK: 6 予算
    private var budgetCard: some View {
        let st = AISettingsLogic.budgetState(budget: hub.budget, spend: hub.spend)
        let tint: Color = st == .over ? .red : st == .warn ? .orange : .accentColor
        var foot = "月の概算額です。80%で警告します。設定は保存後に反映します。"
        if st == .warn { foot = "予算の 80% を超えました。残りにご注意ください。" }
        if st == .over { foot = "今月の概算が予算に達しました。" }
        if hub.unknown > 0 { foot += "（料金がわからない呼び出しが \(hub.unknown) 件あり、合計には含まれていません）" }
        return Card("今月の予算", footer: foot) {
            Row(title: "月の予算（米ドル）", detail: "0 で無効") {
                TextField("0", text: Binding(get: { ui.budgetText }, set: { ui.budgetText = $0; if let v = Double($0.trimmingCharacters(in: .whitespaces)), v >= 0 { hub.budget = v } else if $0.isEmpty { hub.budget = 0 } }))
                    .textFieldStyle(.roundedBorder).frame(width: 100).multilineTextAlignment(.trailing)
            }
            Row(title:"予算到達後の送信を止める",detail:"概算に基づく次回からの停止です。単価不明分や発生済み料金は防げません") {
                Toggle("",isOn:$hub.stopWhenOver).labelsHidden().toggleStyle(.switch)
            }
            if hub.unknown > 0 {
                Text("単価不明：\(hub.unknown)件は合計に含まれません").font(.caption).foregroundColor(.orange).padding(8)
            }
            Row(title: "今月の利用額", detail: nil, last: true) {
                HStack(spacing: 8) {
                    if st != .off { ProgressView(value: AISettingsLogic.ratio(budget: hub.budget, spend: hub.spend)).tint(tint).frame(width: 110) }
                    Text(AISettingsLogic.money(hub.spend) + (st == .off ? "" : " / " + AISettingsLogic.money(hub.budget))).font(.system(size: 12).monospacedDigit()).foregroundColor(st == .over ? .red : st == .warn ? .orange : .secondary)
                }
            }
        }
    }

    // MARK: 7 保存
    private var actionBar: some View {
        HStack(spacing: 10) {
            Button("この設定で保存") { AISettingsLogic.apply(.save, hub) }.keyboardShortcut(.defaultAction).disabled(hub.busy || !numbersValid)
            if hub.busy { ProgressView().controlSize(.small) }
            if !hub.status.isEmpty { Text(hub.status).font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
