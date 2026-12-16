import AppKit
import Combine

final class AIHub: ObservableObject {
    static let storeKey = "ai.profileStore.v1"
    @Published var profiles:[AIProfile]
    @Published var activeID:UUID
    @Published var draft:AIProfile
    @Published var models = [AIModel]()
    @Published var status = ""
    @Published var busy = false
    @Published var stopWhenOver = false
    private var committedStop = false
    private var editedRates:[String:(Double?,Double?)] = [:]
    @Published var budget:Double
    @Published var spend = 0.0
    @Published var unknown = 0
    @Published var keySaved = false
    private var committedBudget:Double
    private let defaults:UserDefaults
    private let keys = AIKeys()
    private let client:AIClient
    private var memory = AIHistory()
    private var generation = 0
    private var lastCharacter:String?
    private var invalidStore = false
    var active:AIProfile? { profiles.first { $0.id == activeID } }
    init(defaults:UserDefaults = .standard,client:AIClient = AIClient()) {
        self.client = client
        self.defaults = defaults
        let data = defaults.data(forKey:Self.storeKey)
        if let data, let s = try? JSONDecoder().decode(AIStore.self,from:data),
           let p = s.profiles.first(where:{$0.id == s.activeID}), Set(s.profiles.map(\.id)).count == s.profiles.count {
            profiles = s.profiles; draft = p; activeID = p.id; budget = s.budget; committedBudget = s.budget
            stopWhenOver = s.stopWhenOver ?? false; committedStop = s.stopWhenOver ?? false
        } else {
            var p = AIProfile()
            if let old = defaults.string(forKey:"chatBase"), !old.isEmpty {
                p.provider = AIProvider.allCases.first { $0.base == old } ?? .custom
                p.base = old; p.useKey = p.provider.requiresKey
                if (try? p.validated()) == nil { p.base = ""; p.provider = .custom }
            }
            p.model = defaults.string(forKey:"chatModel") ?? ""
            profiles = [p]; activeID = p.id; draft = p; budget = 0; committedBudget = 0
            if data != nil { invalidStore = true; status = "保存済み設定を読み込めません。上書きせず通信を停止しました。" }
        }
        refreshBill()
    }
    private func error(_ e:Error) { status = (e as? AIError)?.errorDescription ?? "操作を完了できませんでした。" }
    private func confirm(_ title:String,_ detail:String,_ action:String) -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = detail
        a.addButton(withTitle:"キャンセル"); a.addButton(withTitle:action)
        return a.runModal() == .alertSecondButtonReturn
    }
    func refreshKey() { keySaved = (try? draft.validated()).map { keys.contains($0) } ?? false }
    private func resetState() { editedRates = [:]; models = []; status = ""; refreshKey() }
    func select(_ id:UUID) {
        guard !busy,let p = profiles.first(where:{$0.id == id}) else { return }
        draft = p; resetState()
    }
    func create() {
        guard !busy else { return }
        var p = AIProfile(); p.name = "プロファイル \(profiles.count+1)"; draft = p; resetState()
    }
    func changeProvider(_ p:AIProvider) {
        guard p != draft.provider else { return }
        draft.provider = p; draft.base = p.base; draft.useKey = p.requiresKey
        draft.model = ""; draft.fallback = nil; draft.inputRate = nil; draft.outputRate = nil
        draft.maxTokens = min(draft.maxTokens,p.maxTokensLimit); draft.thinking = nil; draft.reasoningBudget = nil; resetState()
    }
    func changeBase(_ s:String) {
        guard draft.provider.editable, draft.base != s else { return }
        draft.base = s; draft.useKey = false; draft.fallback = nil
        draft.model = ""; draft.inputRate = nil; draft.outputRate = nil; resetState()
    }
    func changeModel(_ s:String) {
        if !draft.model.isEmpty && (draft.inputRate != nil || draft.outputRate != nil) {
            editedRates[draft.model] = (draft.inputRate,draft.outputRate)
        }
        let initial = draft.model.isEmpty && editedRates.isEmpty
        let found = models.first { $0.id == s }
        let manual = editedRates[s]
        draft.inputRate = manual?.0 ?? found?.inputRate ?? (initial ? draft.inputRate : nil)
        draft.outputRate = manual?.1 ?? found?.outputRate ?? (initial ? draft.outputRate : nil)
        draft.model = s
    }
    private func persist(_ store:AIStore) throws {
        guard !invalidStore else { throw AIError.invalid("既存の設定を保護するため保存できません。") }
        let raw = try JSONEncoder().encode(store); defaults.set(raw,forKey:Self.storeKey)
        guard defaults.data(forKey:Self.storeKey) == raw else { throw AIError.invalid("設定を保存できません。") }
        profiles = store.profiles; activeID = store.activeID; committedBudget = store.budget; committedStop = store.stopWhenOver ?? false
    }
    func save() {
        guard !busy else { return }
        do {
            let p = try draft.validated()
            guard budget.isFinite, budget >= 0, !profiles.contains(where:{$0.id != p.id && $0.name == p.name}) else {throw AIError.invalid("名前の重複と月額予算を確認してください。")}
            let old = profiles.first { $0.id == p.id }
            if let old, old.base != p.base, keys.contains(old) {
                guard confirm("接続先を変更しますか？", "以前のキーは送られません。キーチェーンには残ります。削除する場合は元の接続先で先に削除してください。", "変更する") else { return }
            }
            if let id = p.fallback {
                guard let other = profiles.first(where:{$0.id == id}), !other.model.isEmpty else { throw AIError.invalid("代替先のモデルを指定してください。") }
                if old?.fallback != id || old?.base != p.base {
                    guard confirm("代替先への送信を許可しますか？", "混雑・一時停止（HTTP 429/502/503/504）の場合のみ、今回の入力とキャラ設定を \(other.base)（\(other.model)）へ1回だけ送ります。会話履歴は渡しません。追加料金が生じる場合があります。", "許可して保存") else { return }
                }
            }
            var store = AIStore(profiles:profiles,activeID:activeID,budget:budget)
            store.stopWhenOver = stopWhenOver
            store.apply(p); try persist(store)
            if old != p { memory.clear(p.id); generation += 1 }
            draft = p; refreshKey(); refreshBill()
            status = "「\(p.name)」を使用中です。" + (p.useKey && !keySaved ? "次にキーを登録してください。" : "")
        } catch { self.error(error) }
    }
    func deleteProfile() {
        guard !busy,profiles.count > 1,let p = profiles.first(where:{$0.id == draft.id}) else {status = "保存したプロファイルを1つ以上残してください。";return}
        guard confirm("「\(p.name)」を削除しますか？","代替先からも外します。キーは自動削除しません。不要な場合は先にキーを削除してください。","削除") else {return}
        let rest = profiles.filter {$0.id != p.id}
        var store = AIStore(profiles:rest,activeID:p.id == activeID ? rest[0].id : activeID,budget:committedBudget)
        store.stopWhenOver = committedStop
        store.detach(p.id)
        do {try persist(store); memory.clear(p.id); select(activeID); status = "削除しました。現在：" + draft.name} catch {self.error(error)}
    }
    private func keyTarget() throws -> AIProfile {
        let p = try draft.validated()
        guard !invalidStore, p.base.hasPrefix("https://"),profiles.contains(where:{$0.id == p.id && $0.provider == p.provider && $0.base == p.base}),defaults.data(forKey:Self.storeKey) != nil else {
            throw AIError.invalid("先に HTTPS の接続先を保存してください。")
        }
        return p
    }
    func editKey() {
        guard !busy else { return }
        do {
            var p = try keyTarget(); p.useKey = true
            let a = NSAlert(); a.messageText = "API キーをキーチェーンに保存"
            a.informativeText = p.name + "\n" + p.base + "\n既存のキーがあれば置き換えます。"
            let input = NSSecureTextField(frame:NSRect(x:0,y:0,width:320,height:26)); input.placeholderString = "API キー（非表示）"
            a.accessoryView = input; a.window.initialFirstResponder = input
            a.addButton(withTitle:"保存");a.addButton(withTitle:"キャンセル")
            defer { input.stringValue = "" }
            guard a.runModal() == .alertFirstButtonReturn else {return}
            try keys.store(input.stringValue,for:p); draft.useKey = true; refreshKey(); memory.clear(p.id); generation += 1
            status = "キーチェーンに登録しました。" + (profiles.first(where:{$0.id==p.id})?.useKey == true ? "" : "鍵を使用するには設定も保存してください。")
        } catch { self.error(error) }
    }
    func removeKey() {
        guard !busy else {return}
        do {let p = try keyTarget(); guard confirm("キーを削除しますか？",p.base + "\nキーチェーンから削除します。元に戻せません。","削除") else {return}
            try keys.remove(p); refreshKey(); memory.clear(p.id); generation += 1; status = "キーを削除しました。"
        } catch { self.error(error) }
    }
    func fetchModels() { discover(list:true) }
    func test() { discover(list:false) }
    private func discover(list:Bool) {
        guard !busy,!invalidStore else {return}
        busy = true; status = "接続を確認中…"; let input = draft
        Task { @MainActor in
            defer { self.busy = false }
            do {
                let p = try input.validated()
                if !list, p.provider == .openRouter {
                    try await client.verifyRouter(p,key:keys.read(p))
                    status = input == draft ? "OpenRouter でキーの認証に成功しました。" : "設定変更後に再確認してください。"
                    return
                }
                let key = p.provider == .openRouter ? nil : try keys.read(p)
                let found = try await client.models(p,key:key)
                guard input == draft else { status = "設定が変わったため再取得してください。";return }
                if list { models = found }
                status = "一覧取得に成功（\(found.count)件）。生成・課金権限は未確認です。"
            } catch { self.error(error) }
        }
    }
    var currentCharacter:String { defaults.string(forKey:"character") ?? "" }
    func style(for character:String) -> String { draft.style(character) }
    func setCharacterStyle(_ style:String,for character:String) {
        var styles = draft.characterStyles ?? [:]
        styles[character] = style.isEmpty ? nil : String(style.prefix(500))
        draft.characterStyles = styles.isEmpty ? nil : styles
    }
    func clearHistory() { generation += 1; memory = AIHistory(); status = "すべての会話履歴を消去しました。" }
    private func bill(_ key:String) -> AIBill {
        defaults.data(forKey:key).flatMap { try? JSONDecoder().decode(AIBill.self,from:$0) } ?? AIBill()
    }
    func refreshBill() { let x = bill(AIBill.period()); spend = x.total; unknown = x.unknown }
    private func charge(_ usage:AIUsage,_ p:AIProfile) -> String? {
        let period = AIBill.period(); var x = bill(period)
        let prior = x.total; x.record(usage,profile:p)
        if let raw = try? JSONEncoder().encode(x) { defaults.set(raw,forKey:period) }
        spend = x.total; unknown = x.unknown
        if x.warning(budget:committedBudget),prior < committedBudget*0.8 || (prior < committedBudget && x.total >= committedBudget) {
            return x.total >= committedBudget ? "今月の概算が設定予算に達しました。" : "今月の概算が予算の80%に達しました。"
        }
        return nil
    }
    @MainActor func respond(user:String,system:String) async throws -> (String,String?) {
        guard !invalidStore,!busy,let first = active else {throw AIError.invalid("AI 設定をご確認ください。")}
        refreshBill()
        if committedStop && committedBudget > 0 && spend >= committedBudget {
            throw AIError.invalid("今月の概算が予算に達したため送信を停止しました。")
        }
        busy = true; defer {busy = false}
        let character = currentCharacter
        if lastCharacter != character { memory = AIHistory(); generation += 1; lastCharacter = character }
        let stamp = generation
        @MainActor func send(_ current:AIProfile,backup:Bool) async throws -> (String,String?) {
            var p = try current.validated()
            let key = try keys.read(p)
            if p.model.isEmpty {
                guard !p.provider.requiresKey, !p.useKey, let host = URL(string:p.base)?.host, AIProfile.local(host) else {throw AIError.invalid("設定でモデルを選択してください。")}
                guard let id = try await client.models(p,key:key).first?.id else {throw AIError.malformed}; p.model = id
            }
            let h = backup ? [] : memory.turns(p)
            let reply = try await client.chat(p,key:key,system:system+"\n"+p.style(character),history:h,user:user)
            let warning = charge(reply.usage,p)
            let text = ChatLogic.tidy(reply.text)
            if stamp == generation && !backup { memory.append(user,text,to:p) }
            return ((backup ? "代替：\(p.name)\n" : "") + text,warning)
        }
        do { return try await send(first,backup:false) }
        catch let failure as AIError {
            guard AIPolicy.retry(failure), let id = first.fallback, id != first.id, let other = profiles.first(where:{$0.id == id}) else { throw failure }
            return try await send(other,backup:true)
        }
    }
}
