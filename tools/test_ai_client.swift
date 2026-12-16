import Foundation

// 外部通信なし：URLProtocol で全リクエストを捕捉する。
final class Stub: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest, Data) -> (Int, [String:String], Data))?
    nonisolated(unsafe) static var seen: [(URLRequest, Data)] = []
    nonisolated(unsafe) static var redirectTo: String?
    nonisolated(unsafe) static var failWith: URLError.Code?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var body = Data()
        if let s = request.httpBodyStream {
            s.open(); var buf = [UInt8](repeating:0,count:4096)
            while s.hasBytesAvailable { let n = s.read(&buf,maxLength:4096); if n <= 0 {break}; body.append(buf,count:n) }
            s.close()
        } else if let b = request.httpBody { body = b }
        Stub.seen.append((request, body))
        if let f = Stub.failWith { client?.urlProtocol(self, didFailWithError: URLError(f)); return }
        if let r = Stub.redirectTo, request.url?.absoluteString != r {
            let to = URL(string:r)!
            let resp = HTTPURLResponse(url:request.url!,statusCode:302,httpVersion:nil,headerFields:["Location":r])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url:to), redirectResponse: resp)
            // 追従拒否時は 302 応答がそのまま届く
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let (code, h, d) = Stub.handler!(request, body)
        let resp = HTTPURLResponse(url:request.url!,statusCode:code,httpVersion:nil,headerFields:h)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: d)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class LongStub: URLProtocol {
    nonisolated(unsafe) static var hits = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        LongStub.hits += 1
        let resp = HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"choices":[{"message":{"content":"long"}}]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    if !c() { print("FAIL line \(line): \(m)"); exit(1) }
}
func json(_ s: String) -> Data { s.data(using:.utf8)! }
func obj(_ d: Data) -> [String:Any] { (try? JSONSerialization.jsonObject(with:d)) as? [String:Any] ?? [:] }
func reset() { Stub.handler = nil; Stub.seen = []; Stub.redirectTo = nil; Stub.failWith = nil }
func prof(_ p: AIProvider, model: String = "m1") -> AIProfile {
    var a = AIProfile(); a.provider = p; a.base = p.base; a.model = model; a.useKey = p.requiresKey
    a.maxTokens = 300; a.temperature = 0.5; a.history = 2
    return a
}
func expectError(_ e: AIError, _ block: () async throws -> Void) async {
    do { try await block(); check(false, "エラーが出るはず \(e)") }
    catch let x as AIError { if case .invalid = e { if case .invalid = x {} else { check(false, "期待 invalid") } } else { check("\(x)" == "\(e)", "期待 \(e) 実際 \(x)") } }
    catch { check(false, "AIError 以外 \(error)") }
}

@main struct Checks {
    static func main() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [Stub.self]
        let c = AIClient(configuration: cfg)
        let secret = "sk-TESTSECRET-123"

        // --- OpenAI 互換 chat（OpenRouter）：Bearer・履歴・料金
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"こんにちは"}}],"usage":{"prompt_tokens":10,"completion_tokens":5,"cost":0.0004}}"#)) }
        var p = prof(.openRouter)
        let previous = Stub.handler
        Stub.handler = { _,_ in (200,[:],json(#"{"data":{"limit":null}}"#)) }
        try await c.verifyRouter(p,key:secret)
        check(Stub.seen.last?.0.url?.path == "/api/v1/key", "OpenRouter credential test")
        reset(); Stub.handler = previous
        let hist = [("u1","a1"),("u2","a2"),("u3","a3")]
        var r = try await c.chat(p, key: secret, system: "SYS", history: hist, user: "now")
        check(r.text == "こんにちは", "text")
        check(r.usage.input == 10 && r.usage.output == 5 && r.usage.cost == 0.0004, "usage cost from provider")
        var (req, body) = Stub.seen[0]
        check(req.url!.absoluteString == "https://openrouter.ai/api/v1/chat/completions", "url \(req.url!)")
        check(req.httpMethod == "POST", "post")
        check(req.value(forHTTPHeaderField:"Authorization") == "Bearer \(secret)", "bearer")
        var o = obj(body)
        let msgs = o["messages"] as! [[String:Any]]
        check(msgs.map{$0["role"] as! String} == ["system","user","assistant","user","assistant","user"], "roles \(msgs.map{$0["role"]!})")
        check((msgs[1]["content"] as! String) == "u2" && (msgs.last!["content"] as! String) == "now", "history は直近2組")
        check(o["model"] as? String == "m1" && o["max_tokens"] as? Int == 300 && o["temperature"] as? Double == 0.5, "params")
        check(o["stream"] == nil, "no stream")

        // 履歴0 / system空
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":[{"type":"text","text":"A"},{"type":"text","text":"B"}]}}]}"#)) }
        p.history = 0
        r = try await c.chat(p, key: secret, system: "", history: hist, user: "x")
        check(r.text == "AB", "parts")
        check((obj(Stub.seen[0].1)["messages"] as! [Any]).count == 1, "history 0")
        check(r.usage.input == nil && r.usage.cost == nil, "usage unknown")

        // 料金計算：プロファイル単価
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"x"}}],"usage":{"prompt_tokens":1000000,"completion_tokens":500000}}"#)) }
        p = prof(.openAI); p.inputRate = 2; p.outputRate = 10
        r = try await c.chat(p, key: secret, system: "s", history: [], user: "x")
        check(abs((r.usage.cost ?? -1) - 7.0) < 1e-9, "cost \(String(describing:r.usage.cost))")
        p.outputRate = nil
        r = try await c.chat(p, key: secret, system: "s", history: [], user: "x")
        check(r.usage.cost == nil, "片方不明なら nil")

        // OpenAI 新モデル：max_completion_tokens、temperature 非送信
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"x"}}]}"#)) }
        for m in ["gpt-5-mini","o3","o4-mini"] {
            Stub.seen = []
            _ = try await c.chat(prof(.openAI, model:m), key: secret, system: "s", history: [], user: "x")
            o = obj(Stub.seen[0].1)
            check(o["max_completion_tokens"] as? Int == 300 && o["max_tokens"] == nil && o["temperature"] == nil, "新モデル \(m)")
        }
        Stub.seen = []
        _ = try await c.chat(prof(.openAI, model:"gpt-4o"), key: secret, system: "s", history: [], user: "x")
        o = obj(Stub.seen[0].1)
        check(o["max_completion_tokens"] as? Int == 300 && o["temperature"] as? Double == 0.5, "gpt-4o")
        // 他社は max_tokens
        Stub.seen = []
        _ = try await c.chat(prof(.groq), key: secret, system: "s", history: [], user: "x")
        check(obj(Stub.seen[0].1)["max_tokens"] as? Int == 300, "groq max_tokens")

        // --- Anthropic
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"content":[{"type":"text","text":"やあ"},{"type":"text","text":"!"}],"usage":{"input_tokens":7,"output_tokens":3}}"#)) }
        p = prof(.anthropic, model: "claude-x"); p.inputRate = 1; p.outputRate = 5
        r = try await c.chat(p, key: secret, system: "SYS", history: hist, user: "now")
        check(r.text == "やあ!" && r.usage.input == 7 && r.usage.output == 3, "anthropic reply")
        check(abs((r.usage.cost ?? -1) - (7.0/1e6 + 15.0/1e6)) < 1e-12, "anthropic cost")
        (req, body) = Stub.seen[0]
        check(req.url!.absoluteString == "https://api.anthropic.com/v1/messages", "anthropic url")
        check(req.value(forHTTPHeaderField:"x-api-key") == secret, "x-api-key")
        check(req.value(forHTTPHeaderField:"Authorization") == nil, "no bearer for anthropic")
        check(req.value(forHTTPHeaderField:"anthropic-version") == "2023-06-01", "version")
        o = obj(body)
        check(o["system"] as? String == "SYS" && o["max_tokens"] as? Int == 300 && o["model"] as? String == "claude-x", "anthropic body")
        let am = o["messages"] as! [[String:Any]]
        check(am.map{$0["role"] as! String} == ["user","assistant","user","assistant","user"] && am.allSatisfy{($0["role"] as! String) != "system"}, "anthropic roles")

        // --- 鍵の扱い
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"x"}}]}"#)) }
        await expectError(.missingKey) { _ = try await c.chat(prof(.openAI), key: nil, system: "", history: [], user: "x") }
        await expectError(.missingKey) { _ = try await c.chat(prof(.openAI), key: "  ", system: "", history: [], user: "x") }
        await expectError(.invalid("")) { _ = try await c.chat(prof(.openAI), key: "bad\nkey", system: "", history: [], user: "x") }
        check(Stub.seen.isEmpty, "鍵なしは送信しない")
        // ローカル：鍵なしで OK、Authorization なし
        var l = prof(.lmStudio, model: "local"); l.useKey = false
        _ = try await c.chat(l, key: secret, system: "", history: [], user: "x")
        check(Stub.seen[0].0.value(forHTTPHeaderField:"Authorization") == nil, "useKey=false なら鍵を送らない")
        // ローカル任意鍵 https custom
        Stub.seen = []
        var cu = prof(.custom, model:"m"); cu.base = "https://example.org/v1"; cu.useKey = true
        _ = try await c.chat(cu, key: secret, system: "", history: [], user: "x")
        check(Stub.seen[0].0.value(forHTTPHeaderField:"Authorization") == "Bearer \(secret)", "custom key")
        // http に鍵は送らない
        Stub.seen = []
        var h = prof(.custom, model:"m"); h.base = "http://127.0.0.1:1234/v1"; h.useKey = true
        await expectError(.invalid("")) { _ = try await c.chat(h, key: secret, system: "", history: [], user: "x") }
        check(Stub.seen.isEmpty, "http+鍵は送信しない")
        // モデル未設定
        await expectError(.invalid("")) { _ = try await c.chat(prof(.openAI, model:""), key: secret, system: "", history: [], user: "x") }
        check(Stub.seen.isEmpty, "モデル空は送信しない")

        // --- エラー写像：応答本文・鍵・URL を含めない
        for (code, exp) in [(401, AIError.auth),(403, .auth),(429, .status(429)),(500, .status(500)),(404,.status(404))] {
            reset()
            Stub.handler = { _, _ in (code, [:], json(#"{"error":{"message":"leak sk-TESTSECRET-123 user said hello"}}"#)) }
            do { _ = try await c.chat(prof(.openAI), key: secret, system: "", history: [], user: "hello private")
                 check(false, "エラーのはず") }
            catch let e as AIError {
                check("\(e)" == "\(exp)", "code \(code) -> \(e)")
                let text = "\(e) \(e.localizedDescription) \((e as NSError).userInfo)"
                for bad in [secret, "hello", "private", "m1", "api.openai.com", "leak"] { check(!text.contains(bad), "漏洩 \(bad)") }
            }
        }
        reset(); Stub.failWith = .notConnectedToInternet
        await expectError(.transport) { _ = try await c.chat(prof(.openAI), key: secret, system: "", history: [], user: "x") }
        reset(); Stub.handler = { _, _ in (200, [:], json("not json")) }
        await expectError(.malformed) { _ = try await c.chat(prof(.openAI), key: secret, system: "", history: [], user: "x") }
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":""}}]}"#)) }
        await expectError(.malformed) { _ = try await c.chat(prof(.openAI), key: secret, system: "", history: [], user: "x") }
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"content":[]}"#)) }
        await expectError(.malformed) { _ = try await c.chat(prof(.anthropic), key: secret, system: "", history: [], user: "x") }
        // 巨大応答
        reset(); Stub.handler = { _, _ in (200, [:], Data(repeating: 0x20, count: 5_000_000)) }
        await expectError(.malformed) { _ = try await c.chat(prof(.openAI), key: secret, system: "", history: [], user: "x") }

        // --- リダイレクト拒否（鍵を別先へ送らない）
        reset(); Stub.redirectTo = "https://evil.example.org/steal"
        Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"x"}}]}"#)) }
        do { _ = try await c.chat(prof(.openAI), key: secret, system: "", history: [], user: "x"); check(false, "リダイレクトは失敗のはず") }
        catch let e as AIError {
            switch e { case .status(let s): check(s == 302, "302"); case .transport: break; default: check(false, "redirect error \(e)") }
        }
        check(Stub.seen.allSatisfy { $0.0.url!.host == "api.openai.com" }, "追従して送信してはならない")
        reset(); Stub.redirectTo = "https://evil.example.org/steal"
        Stub.handler = { _, _ in (200, [:], json(#"{"data":[]}"#)) }
        do { _ = try await c.models(prof(.openAI), key: secret); check(false, "models もリダイレクト拒否") } catch is AIError {}
        check(Stub.seen.allSatisfy { $0.0.url!.host == "api.openai.com" }, "models 追従なし")

        // --- models
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"data":[{"id":"b"},{"id":"a"},{"id":"a"},{"id":""},{"x":1}]}"#)) }
        var ms = try await c.models(prof(.openAI), key: secret)
        check(ms.map{$0.id} == ["a","b"], "sorted unique \(ms.map{$0.id})")
        check(Stub.seen[0].0.httpMethod == "GET" && Stub.seen[0].0.url!.absoluteString == "https://api.openai.com/v1/models", "models url")
        check(Stub.seen[0].0.value(forHTTPHeaderField:"Authorization") == "Bearer \(secret)", "models bearer")
        check(ms.allSatisfy{$0.inputRate == nil && $0.outputRate == nil}, "no price")
        // OpenRouter 価格：USD/token -> USD/百万
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"data":[{"id":"x/y","pricing":{"prompt":"0.000003","completion":"0.000015"}},{"id":"free","pricing":{"prompt":"0","completion":"0"}},{"id":"var","pricing":{"prompt":"-1","completion":"-1"}},{"id":"bad","pricing":{"prompt":"abc"}}]}"#)) }
        ms = try await c.models(prof(.openRouter), key: nil)
        let d = Dictionary(uniqueKeysWithValues: ms.map{($0.id,$0)})
        check(abs((d["x/y"]!.inputRate ?? -1) - 3) < 1e-9 && abs((d["x/y"]!.outputRate ?? -1) - 15) < 1e-9, "openrouter price")
        check(d["free"]!.inputRate == 0 && d["free"]!.outputRate == 0, "free")
        check(d["var"]!.inputRate == nil && d["bad"]!.inputRate == nil && d["bad"]!.outputRate == nil, "不明は nil")
        check(Stub.seen[0].0.value(forHTTPHeaderField:"Authorization") == nil, "OpenRouter 鍵なし models は匿名可")
        // Anthropic models
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"data":[{"id":"claude-a","type":"model"}],"has_more":false}"#)) }
        ms = try await c.models(prof(.anthropic), key: secret)
        check(ms.map{$0.id} == ["claude-a"], "anthropic models")
        let u = Stub.seen[0].0
        check(u.url!.path == "/v1/models" && u.value(forHTTPHeaderField:"x-api-key") == secret && u.value(forHTTPHeaderField:"anthropic-version") == "2023-06-01", "anthropic models req")
        // 必須鍵なし
        reset()
        await expectError(.missingKey) { _ = try await c.models(prof(.gemini), key: nil) }
        check(Stub.seen.isEmpty, "鍵なし未送信")
        reset(); Stub.handler = { _, _ in (401, [:], json("secret body")) }
        await expectError(.auth) { _ = try await c.models(prof(.openAI), key: secret) }
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"nodata":1}"#)) }
        await expectError(.malformed) { _ = try await c.models(prof(.openAI), key: secret) }
        // 未検証 base の防御
        var bad = prof(.custom); bad.base = "ftp://x"
        await expectError(.invalid("")) { _ = try await c.models(bad, key: nil) }
        // --- NVIDIA NIM：URL・Bearer・思考パラメータ
        reset()
        Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"finish_reason":"stop","message":{"role":"assistant","reasoning_content":"SECRET THOUGHT","content":"こんにちは"}}],"usage":{"prompt_tokens":3,"completion_tokens":9}}"#)) }
        var nv = prof(.nvidia, model: "nvidia/nemotron-3.5-lightning-30b-a3b")
        r = try await c.chat(nv, key: secret, system: "S", history: [], user: "x")
        check(r.text == "こんにちは" && !r.text.contains("THOUGHT"), "nvidia: reasoning_content は返事に混ぜない")
        (req, body) = Stub.seen[0]; o = obj(body)
        check(req.url!.absoluteString == "https://integrate.api.nvidia.com/v1/chat/completions", "nvidia url \(req.url!)")
        check(req.value(forHTTPHeaderField:"Authorization") == "Bearer \(secret)", "nvidia bearer")
        check(o["max_tokens"] as? Int == 300 && o["chat_template_kwargs"] == nil && o["reasoning_budget"] == nil && o["stream"] == nil, "nvidia 既定は思考指定なし")
        // 思考オン：enable_thinking=true + reasoning_budget
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"ok"}}]}"#)) }
        nv.maxTokens = 2048; nv.thinking = true; nv.reasoningBudget = 1024
        _ = try await c.chat(nv, key: secret, system: "S", history: [], user: "x")
        o = obj(Stub.seen[0].1)
        let kw = o["chat_template_kwargs"] as? [String:Any]
        check(kw?["enable_thinking"] as? Bool == true && o["reasoning_budget"] as? Int == 1024 && o["max_tokens"] as? Int == 2048, "nvidia 思考オン \(o)")
        check(Stub.seen[0].0.timeoutInterval == 200, "思考ありは待ち時間を長く")
        // 思考「任せる」でも長い待ち時間（既定で思考するモデル対策）
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"ok"}}]}"#)) }
        var auto = nv; auto.thinking = nil; auto.reasoningBudget = nil
        _ = try await c.chat(auto, key: secret, system: "S", history: [], user: "x")
        check(Stub.seen[0].0.timeoutInterval == 200, "任せるも長い待ち時間")
        // 思考オフ：enable_thinking=false のみ
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"ok"}}]}"#)) }
        nv.thinking = false; nv.reasoningBudget = nil
        _ = try await c.chat(nv, key: secret, system: "S", history: [], user: "x")
        o = obj(Stub.seen[0].1)
        check((o["chat_template_kwargs"] as? [String:Any])?["enable_thinking"] as? Bool == false && o["reasoning_budget"] == nil, "nvidia 思考オフ")
        check(Stub.seen[0].0.timeoutInterval == 60, "思考なしは既定の待ち時間")
        // 他の接続先には思考パラメータを送らない（保存値が残っていても）
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"ok"}}]}"#)) }
        var other = prof(.groq); other.thinking = true; other.reasoningBudget = 512
        _ = try await c.chat(other, key: secret, system: "S", history: [], user: "x")
        o = obj(Stub.seen[0].1)
        check(o["chat_template_kwargs"] == nil && o["reasoning_budget"] == nil, "非対応の接続先には送らない")
        // 長さ上限で本文が空：専用メッセージ（malformed と区別）
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"finish_reason":"length","message":{"content":null,"reasoning_content":"..."}}]}"#)) }
        await expectError(.invalid("")) { _ = try await c.chat(nv, key: secret, system: "", history: [], user: "x") }
        do { _ = try await c.chat(nv, key: secret, system: "", history: [], user: "x"); check(false, "空はエラー") }
        catch { check((error as? AIError)?.errorDescription?.contains("上限") == true, "length 空の専用メッセージ \(error)") }
        // long/short セッションの取り違えを検出（別 URLProtocol で経路を分ける）
        let cfgS = URLSessionConfiguration.ephemeral; cfgS.protocolClasses = [Stub.self]
        let cfgL = URLSessionConfiguration.ephemeral; cfgL.protocolClasses = [LongStub.self]
        let c2 = AIClient(configuration: cfgS, longConfiguration: cfgL)
        reset(); LongStub.hits = 0; Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"message":{"content":"short"}}]}"#)) }
        var tp = nv; tp.thinking = true; tp.reasoningBudget = 1024; tp.maxTokens = 2048
        r = try await c2.chat(tp, key: secret, system: "", history: [], user: "x")
        check(r.text == "long" && LongStub.hits == 1 && Stub.seen.isEmpty, "思考オンは long セッション")
        tp.thinking = false; tp.reasoningBudget = nil
        r = try await c2.chat(tp, key: secret, system: "", history: [], user: "x")
        check(r.text == "short" && LongStub.hits == 1 && Stub.seen.count == 1, "思考オフは通常セッション")
        reset(); Stub.handler = { _, _ in (200, [:], json(#"{"choices":[{"finish_reason":"stop","message":{"content":""}}]}"#)) }
        await expectError(.malformed) { _ = try await c.chat(nv, key: secret, system: "", history: [], user: "x") }
        // 長い待ち時間の設定
        check(AIClient.makeLongConfiguration().timeoutIntervalForRequest == 200 && AIClient.makeLongConfiguration().httpCookieStorage == nil, "long 設定")
        // リクエスト設定：Cookie/キャッシュ無効
        check(AIClient.makeConfiguration().httpCookieStorage == nil && AIClient.makeConfiguration().urlCache == nil, "cookie/cache 無効")
        print("OK ai client")
    }
}
