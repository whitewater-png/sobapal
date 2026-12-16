import Foundation
@main struct KeyChecks {
    static func main() throws {
        let vault = AIKeys(service:"jp.ryo.deskpet.test."+UUID().uuidString)
        var p = AIProfile(); p.provider = .openAI; p.base = p.provider.base; p.useKey = true
        let probe = UUID().uuidString
        try vault.store(probe,for:p)
        defer { try? vault.remove(p) }
        let saved = try vault.read(p)
        precondition(saved == probe && vault.contains(p))
        var q = p; q.id = UUID(); precondition(!vault.contains(q))
        q = p; q.provider = .custom; q.base = "https://example.org/v1";precondition(!vault.contains(q))
        q = p; q.useKey = false; q.provider = .lmStudio; q.base = q.provider.base
        do { try vault.store(probe,for:q); fatalError("HTTP") } catch AIError.invalid { }
        try vault.remove(p); precondition(!vault.contains(p))
        print("OK isolated Keychain create, read, scope and delete")
    }
}
