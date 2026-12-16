// AISettings テスト用 AIHub 代役（Sources には入れない。秘密値なし）
import Foundation
final class AIHub: ObservableObject {
    @Published var profiles: [AIProfile] = [AIProfile()]
    @Published var activeID = UUID()
    @Published var draft = AIProfile()
    @Published var models: [AIModel] = []
    @Published var status = ""
    @Published var busy = false
    @Published var budget = 0.0
    @Published var stopWhenOver = false
    @Published var spend = 0.0
    @Published var unknown = 0
    @Published var keySaved = false
    var calls: [String] = []
    var currentCharacter:String { "" }
    func setCharacterStyle(_ s:String,for character:String) {}
    func refreshBill() {}
    func refreshKey() {}
    init(defaults:UserDefaults = .standard) { activeID = profiles[0].id; draft = profiles[0] }
    func select(_ id: UUID) { calls.append("select"); if let p = profiles.first(where: { $0.id == id }) { draft = p } }
    func create() { calls.append("create"); draft = AIProfile() }
    func changeProvider(_ p: AIProvider) { calls.append("provider"); draft.provider = p; draft.base = p.base }
    func changeBase(_ s: String) { calls.append("base"); draft.base = s }
    func changeModel(_ s: String) { calls.append("model"); draft.model = s }
    func save() { calls.append("save") }
    func deleteProfile() { calls.append("delete") }
    func editKey() { calls.append("editKey") }
    func removeKey() { calls.append("removeKey") }
    func fetchModels() { calls.append("fetch") }
    func test() { calls.append("test") }
    func clearHistory() { calls.append("clear") }
}
