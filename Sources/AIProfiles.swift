import Foundation
import Darwin

enum AIProvider: String, CaseIterable, Codable {
    case openRouter, openAI, gemini, anthropic, deepSeek, groq, nvidia, lmStudio, ollama, custom
    private var info:(String,String) {
        switch self {
        case .openRouter: return ("OpenRouter","https://openrouter.ai/api/v1")
        case .openAI: return ("OpenAI","https://api.openai.com/v1")
        case .gemini: return ("Google Gemini","https://generativelanguage.googleapis.com/v1beta/openai")
        case .anthropic: return ("Anthropic","https://api.anthropic.com/v1")
        case .deepSeek: return ("DeepSeek","https://api.deepseek.com")
        case .groq: return ("Groq","https://api.groq.com/openai/v1")
        case .nvidia: return ("NVIDIA NIM","https://integrate.api.nvidia.com/v1")
        case .lmStudio: return ("LM Studio","http://127.0.0.1:1234/v1")
        case .ollama: return ("Ollama","http://127.0.0.1:11434/v1")
        case .custom: return ("カスタム（OpenAI 互換）","")
        }
    }
    var title:String { info.0 }
    var base:String { info.1 }
    var editable:Bool { self == .lmStudio || self == .ollama || self == .custom }
    var requiresKey:Bool { !editable }
    /// chat_template_kwargs.enable_thinking / reasoning_budget を送れる接続先
    var supportsThinking:Bool { self == .nvidia }
    /// 返事の長さの上限（トークン）。思考を使う接続先だけ大きく取る
    var maxTokensLimit:Int { self == .nvidia ? 16384 : 4096 }
}
struct AIProfile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "ローカル"
    var provider = AIProvider.lmStudio
    var base = AIProvider.lmStudio.base
    var model = ""
    var temperature = 0.7
    var maxTokens = 512
    /// nil = 指定を送らない（モデル任せ）。true/false は対応する接続先だけ送る
    var thinking:Bool? = nil
    var reasoningBudget:Int? = nil
    var history = 4
    var persona = ""
    var characterStyles: [String:String]? = nil
    func style(_ character:String) -> String { characterStyles?[character] ?? persona }
    var inputRate:Double? = nil, outputRate:Double? = nil
    var fallback:UUID? = nil
    var useKey = false
    static func local(_ host:String) -> Bool {
        if ["localhost","::1","[::1]"].contains(host.lowercased()) { return true }
        var addr = in_addr()
        guard inet_pton(AF_INET,host,&addr) == 1 else { return false }
        let ip = UInt32(bigEndian:addr.s_addr)
        return ip >> 24 == 127 || ip >> 24 == 10 || ip >> 16 == 0xc0a8 || ip >> 20 == 0xac1 || ip >> 22 == 0x191
    }
    func validated() throws -> AIProfile {
        var p = self
        p.name = name.trimmingCharacters(in:.whitespacesAndNewlines)
        p.model = model.trimmingCharacters(in:.whitespacesAndNewlines)
        p.base = base.trimmingCharacters(in:.whitespacesAndNewlines)
        while p.base.last == "/" { p.base.removeLast() }
        guard p.base.utf8.count <= 512, let c = URLComponents(string:p.base),let host=c.host,!host.isEmpty,
              c.url != nil, c.user == nil,c.password == nil,c.query == nil,c.fragment == nil,
              !p.base.contains("\\"), !p.base.contains("%"),!p.base.contains(where: { $0.isWhitespace }),
              !c.path.split(separator:"/").contains(where:{ $0 == ".." || $0 == "." }),
              (1...65535).contains(c.port ?? 443),p.provider.editable || p.base == provider.base,
              c.scheme == "https" || (c.scheme == "http" && Self.local(host) && !useKey && provider.editable)
        else { throw AIError.invalid("接続先を確認してください。HTTP は鍵なしのローカル接続専用です。") }
        guard !p.name.isEmpty,p.name.count <= 60, p.model.count <= 240, persona.count <= 500,
              !p.model.contains(where: { $0.isNewline }), (0...1).contains(temperature), (64...provider.maxTokensLimit).contains(maxTokens),
              (0...10).contains(history),fallback != id,
              [inputRate,outputRate].compactMap({$0}).allSatisfy({ (0...1_000_000).contains($0) })
        else { throw AIError.invalid("名前・モデル・料金・代替先などの入力内容を確認してください。") }
        if provider.requiresKey { p.useKey = true }
        if !provider.supportsThinking { p.thinking = nil; p.reasoningBudget = nil }
        else if p.thinking == true {
            let b = p.reasoningBudget ?? 1024
            guard (64...16384).contains(b), b + 64 <= p.maxTokens else {
                throw AIError.invalid("思考の予算は、返事の長さの上限より 64 以上小さくしてください。")
            }
            p.reasoningBudget = b
        } else { p.reasoningBudget = nil }
        return p
    }
}
struct AIUsage { var input:Int? = nil; var output:Int? = nil; var cost:Double? = nil }
struct AIReply { let text:String; let usage:AIUsage }
struct AIModel { let id:String; let inputRate:Double?; let outputRate:Double? }
enum AIError: Error, LocalizedError {
    case invalid(String), auth, transport, status(Int), malformed, missingKey
    var errorDescription:String? {
        switch self {
        case .invalid(let reason):return reason
        case .auth:return "認証できません。キーと権限をご確認ください。"
        case .transport:return "接続できません。通信環境と接続先をご確認ください。"
        case .status(let code):return "サービスの応答：HTTP \(code)"
        case .malformed:return "対応する形式の応答がありません。モデルと設定をご確認ください。"
        case .missingKey:return "この接続先の API キーを登録してください。"
        }
    }
}
