import AppKit
@main struct HubTests {
    @MainActor static func main() async throws {
        let suite = "deskpet.tests."+UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set("http://127.0.0.1:5555/v1",forKey:"chatBase")
        defaults.set("local",forKey:"chatModel")
        let h = AIHub(defaults:defaults)
        precondition(h.draft.base == "http://127.0.0.1:5555/v1" && h.draft.model == "local")
        let first = h.draft.id
        h.save(); h.create();h.changeProvider(.anthropic);h.changeModel("m");h.budget = 2.0;h.save()
        precondition(h.profiles.count == 2 && h.activeID != first && h.draft.useKey)
        let g = AIHub(defaults:defaults)
        precondition(g.budget == 2 && g.activeID == h.activeID && g.draft.model == "m")
        g.select(first);precondition(g.activeID == h.activeID && g.draft.model == "local")
        g.changeProvider(.custom);g.changeBase("http://example.org");g.save();precondition(g.activeID == h.activeID)
        g.select(first);g.save(); precondition(g.activeID == first)
        var local = AIProfile(); local.model = "primary"; local.name = "P"
        var alt = AIProfile(); alt.model = "secondary"; alt.name = "S"; alt.base = "http://127.0.0.1:32123/v1"
        local.fallback = alt.id; alt.inputRate = 1; alt.outputRate = 1
        defaults.set(try JSONEncoder().encode(AIStore(profiles:[local,alt],activeID:local.id,budget:0.00001)),forKey:AIHub.storeKey)
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [RouteRecorder.self]
        let route = AIHub(defaults:defaults,client:AIClient(configuration:config))
        _ = try await route.respond(user:"first",system:"unit")
        let result = try await route.respond(user:"second",system:"unit")
        precondition(RouteRecorder.sizes == [2,4,2] && result.1 != nil && route.unknown == 1)
        do { _ = try await route.respond(user:"third",system:"unit"); fatalError("auth error ignored") } catch AIError.auth {}
        precondition(RouteRecorder.sizes.count == 4)
        route.draft.persona = "default"; route.setCharacterStyle("gentle",for:"A")
        precondition(route.style(for:"A") == "gentle" && route.style(for:"B") == "default")
        route.save(); let saved = AIHub(defaults:defaults)
        precondition(saved.style(for:"A") == "gentle" && saved.style(for:"B") == "default")
        saved.draft.inputRate = 1; saved.draft.outputRate = 3
        saved.changeModel("primary"); precondition(saved.draft.inputRate == 1)
        saved.changeModel("other"); precondition(saved.draft.inputRate == nil)
        saved.changeModel("primary"); precondition(saved.draft.inputRate == 1 && saved.draft.outputRate == 3)
        saved.stopWhenOver = true; saved.save()
        let limited = AIHub(defaults:defaults,client:AIClient(configuration:config))
        do { _ = try await limited.respond(user:"limit",system:"unit");fatalError("missed budget") } catch AIError.invalid { }
        precondition(RouteRecorder.sizes.count == 4)
        let nvh = AIHub(defaults:defaults); nvh.changeProvider(.nvidia)
        precondition(nvh.draft.base == "https://integrate.api.nvidia.com/v1" && nvh.draft.useKey)
        nvh.draft.maxTokens = 16384; nvh.draft.thinking = true; nvh.draft.reasoningBudget = 2048
        nvh.changeProvider(.groq); precondition(nvh.draft.maxTokens == 4096 && nvh.draft.thinking == nil && nvh.draft.reasoningBudget == nil)
        nvh.changeProvider(.nvidia); nvh.draft.maxTokens = 512; precondition(nvh.draft.thinking == nil)
        print("OK migration, persistence, active/draft separation, blocked invalid destination")
    }
}
// Transport fixture. Every URL is intercepted locally, without network access.
final class RouteRecorder: URLProtocol {
    nonisolated(unsafe) static var sizes = [Int]()
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream { stream.open(); defer { stream.close() }; var buf=[UInt8](repeating:0,count:512); while true { let n=stream.read(&buf,maxLength:512); if n <= 0 { break }; data.append(contentsOf:buf.prefix(n)) } }
        let o = try! JSONSerialization.jsonObject(with:data) as! [String:Any]
        Self.sizes.append((o["messages"] as! [Any]).count)
        let code = [200,503,200,401][Self.sizes.count-1]
        let response = HTTPURLResponse(url:request.url!,statusCode:code,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(#"{"choices":[{"message":{"content":"ok"}}],"usage":{"prompt_tokens":10,"completion_tokens":5}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
