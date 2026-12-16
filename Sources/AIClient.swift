import Foundation

// AI 接続クライアント。1 呼び出し = 1 リクエスト（再試行・代替先は呼び出し側）。
// 方針：リダイレクト不追従／Cookie・キャッシュ無効／ログ出力なし／
// エラーは AIError のみ（応答本文・鍵・URL・モデル名・会話を含めない）。
final class AIClient {
    private let session: URLSession
    private let longSession: URLSession   // 思考ありの待ち時間用（非ストリーミングなので長く待つ）
    private static let maxBytes = 4_000_000
    private static let version = "2023-06-01"

    static func makeConfiguration() -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 120
        c.waitsForConnectivity = false
        return c
    }
    static func makeLongConfiguration() -> URLSessionConfiguration {
        let c = makeConfiguration()
        c.timeoutIntervalForRequest = 200
        c.timeoutIntervalForResource = 240
        return c
    }
    init() { session = URLSession(configuration: Self.makeConfiguration()); longSession = URLSession(configuration: Self.makeLongConfiguration()) }
    /// テスト用：URLProtocol 差し替え。
    init(configuration: URLSessionConfiguration, longConfiguration: URLSessionConfiguration? = nil) {
        session = URLSession(configuration: configuration)
        longSession = longConfiguration.map { URLSession(configuration: $0) } ?? session
    }
    deinit { session.finishTasksAndInvalidate(); longSession.finishTasksAndInvalidate() }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse,
                        newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }

    // The public catalog alone does not authenticate an OpenRouter key.
    func verifyRouter(_ profile:AIProfile,key:String?) async throws {
        let p = try profile.validated()
        guard p.provider == .openRouter else { throw AIError.invalid("OpenRouter 専用です。") }
        let k = try Self.keyHeader(p,key,optional:false)
        let request = try Self.request(p,path:"/key",key:k)
        let response = try await send(request)
        guard response["data"] is [String:Any] else { throw AIError.malformed }
    }
    // MARK: 公開 API
    func models(_ profile: AIProfile, key: String?) async throws -> [AIModel] {
        let p = try profile.validated()
        let optionalKey = p.provider == .openRouter   // 一覧のみ匿名可
        let k = try Self.keyHeader(p, key, optional: optionalKey)
        var req = try Self.request(p, path: p.provider == .anthropic ? "/models?limit=1000" : "/models", key: k)
        req.httpMethod = "GET"
        let o = try await send(req)
        guard let arr = o["data"] as? [Any] else { throw AIError.malformed }
        var seen = Set<String>(), out: [AIModel] = []
        for case let m as [String: Any] in arr.prefix(5000) {
            guard var id = m["id"] as? String else { continue }
            if p.provider == .gemini, id.hasPrefix("models/") { id.removeFirst(7) }
            id = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id.count <= 240, !id.contains(where: { $0.isNewline }), seen.insert(id).inserted else { continue }
            var ir: Double? = nil, orate: Double? = nil
            if p.provider == .openRouter, let pr = m["pricing"] as? [String: Any] {
                ir = Self.perMillion(pr["prompt"]); orate = Self.perMillion(pr["completion"])
            }
            out.append(AIModel(id: id, inputRate: ir, outputRate: orate))
        }
        return out.sorted { $0.id < $1.id }
    }

    func chat(_ profile: AIProfile, key: String?, system: String, history: [(String, String)], user: String) async throws -> AIReply {
        let p = try profile.validated()
        guard !p.model.isEmpty else { throw AIError.invalid("モデルを選択してください。") }
        let k = try Self.keyHeader(p, key, optional: false)
        var pairs: [(String, String)] = []
        if p.history > 0 {
            pairs = Array(history.filter { !$0.0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        && !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.suffix(p.history))
        }
        var msgs: [[String: String]] = []
        for (u, a) in pairs { msgs.append(["role": "user", "content": u]); msgs.append(["role": "assistant", "content": a]) }
        msgs.append(["role": "user", "content": user])
        var body: [String: Any]
        if p.provider == .anthropic {
            body = ["model": p.model, "max_tokens": p.maxTokens, "temperature": p.temperature, "messages": msgs]
            if !system.isEmpty { body["system"] = system }
        } else {
            if !system.isEmpty { msgs.insert(["role": "system", "content": system], at: 0) }
            body = ["model": p.model, "messages": msgs]
            if p.provider == .openAI {
                body["max_completion_tokens"] = p.maxTokens
                if !Self.fixedTemperature(p.model) { body["temperature"] = p.temperature }
            } else {
                body["max_tokens"] = p.maxTokens
                body["temperature"] = p.temperature
            }
            if p.provider == .openRouter { body["usage"] = ["include": true] }
            if p.provider == .nvidia, let t = p.thinking {
                body["chat_template_kwargs"] = ["enable_thinking": t]
                if t, let b = p.reasoningBudget { body["reasoning_budget"] = b }
            }
        }
        var req = try Self.request(p, path: p.provider == .anthropic ? "/messages" : "/chat/completions", key: k)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { throw AIError.malformed }
        req.httpBody = data
        let long = p.provider.supportsThinking && p.thinking != false   // 「任せる」でも思考するモデルがあり得る
        if long { req.timeoutInterval = 200 }
        let o = try await send(req, long: long)
        let text: String
        var truncated = false
        var u = AIUsage()
        var providerCost: Double? = nil
        if p.provider == .anthropic {
            guard let parts = o["content"] as? [[String: Any]] else { throw AIError.malformed }
            text = parts.compactMap { ($0["type"] as? String) == "text" ? $0["text"] as? String : nil }.joined()
            truncated = (o["stop_reason"] as? String) == "max_tokens"
            if let us = o["usage"] as? [String: Any] { u.input = Self.int(us["input_tokens"]); u.output = Self.int(us["output_tokens"]) }
        } else {
            guard let ch = (o["choices"] as? [Any])?.first as? [String: Any], let m = ch["message"] as? [String: Any] else { throw AIError.malformed }
            truncated = (ch["finish_reason"] as? String) == "length"   // reasoning_content は読まない（表示しない）
            if let s = m["content"] as? String { text = s }
            else if let parts = m["content"] as? [[String: Any]] { text = parts.compactMap { $0["text"] as? String }.joined() }
            else { text = "" }
            if let us = o["usage"] as? [String: Any] {
                u.input = Self.int(us["prompt_tokens"]); u.output = Self.int(us["completion_tokens"])
                if p.provider == .openRouter, let c = (us["cost"] as? NSNumber)?.doubleValue, c.isFinite, c >= 0 { providerCost = c }
            }
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if truncated { throw AIError.invalid("返事が長さの上限に達して空でした。返事の長さの上限を上げてください。思考を使っている場合は、思考の予算も小さくしてください。") }
            throw AIError.malformed
        }
        if let c = providerCost { u.cost = c }
        else if let i = u.input, let ou = u.output, let ir = p.inputRate, let orr = p.outputRate {
            u.cost = (Double(i) * ir + Double(ou) * orr) / 1_000_000
        }
        return AIReply(text: text, usage: u)
    }

    // MARK: 内部
    /// 鍵ヘッダ値。useKey=false なら送らない。http には鍵を載せない（validated も拒否）。
    private static func keyHeader(_ p: AIProfile, _ key: String?, optional: Bool) throws -> String? {
        let k = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if k.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f || $0.value > 0x7e }) { throw AIError.invalid("API キーに使えない文字が含まれています。") }
        guard p.useKey || optional else { return nil }
        if k.isEmpty { if optional || !p.useKey { return nil }; throw AIError.missingKey }
        guard URL(string: p.base)?.scheme == "https" else { throw AIError.invalid("鍵は HTTPS の接続先にのみ送信できます。") }
        return k
    }
    private static func request(_ p: AIProfile, path: String, key: String?) throws -> URLRequest {
        guard let url = URL(string: p.base + path), url.scheme == "https" || url.scheme == "http" else { throw AIError.invalid("接続先を確認してください。") }
        var r = URLRequest(url: url)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.httpShouldHandleCookies = false
        r.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        if let key {
            if p.provider == .anthropic { r.setValue(key, forHTTPHeaderField: "x-api-key") }
            else { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        }
        if p.provider == .anthropic { r.setValue(version, forHTTPHeaderField: "anthropic-version") }
        return r
    }
    private func send(_ req: URLRequest, long: Bool = false) async throws -> [String: Any] {
        let data: Data, resp: URLResponse
        do { (data, resp) = try await (long ? longSession : session).data(for: req, delegate: NoRedirect()) }
        catch is CancellationError { throw CancellationError() }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }
        catch { throw AIError.transport }
        guard let h = resp as? HTTPURLResponse else { throw AIError.transport }
        switch h.statusCode {
        case 200...299: break
        case 401, 403: throw AIError.auth
        default: throw AIError.status(h.statusCode)
        }
        guard data.count <= Self.maxBytes, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw AIError.malformed }
        return o
    }
    /// o1/o3/o4 系・gpt-5 系は temperature 固定（送ると拒否される）。
    private static func fixedTemperature(_ model: String) -> Bool {
        let m = model.lowercased()
        if m.hasPrefix("gpt-5") && !m.hasPrefix("gpt-5-chat") { return true }
        return m.range(of: #"^o[0-9]"#, options: .regularExpression) != nil
    }
    private static func int(_ v: Any?) -> Int? {
        guard let n = v as? NSNumber, n.doubleValue.isFinite, n.doubleValue >= 0, n.doubleValue < 1e12 else { return nil }
        return n.intValue
    }
    /// OpenRouter の USD/トークン（文字列）→ USD/百万トークン。負値（可変価格）や不正値は nil。
    private static func perMillion(_ v: Any?) -> Double? {
        let d: Double?
        if let s = v as? String { d = Double(s) } else if let n = v as? NSNumber { d = n.doubleValue } else { d = nil }
        guard let x = d, x.isFinite, x >= 0, x < 1 else { return nil }
        return (x * 1e12).rounded() / 1e6
    }
}
