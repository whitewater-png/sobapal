import Foundation
import CryptoKit

enum AIPolicy {
    static func account(_ p:AIProfile) -> String {
        let address = p.provider.rawValue + "\n" + p.base
        return p.id.uuidString + ":" + SHA256.hash(data:Data(address.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    // Ambiguous timeouts could be a billed request. Never resend them automatically.
    static func retry(_ error:AIError) -> Bool {
        guard case .status(let n) = error else { return false }
        return [429,502,503,504].contains(n)
    }
}
struct AIStore: Codable {
    var profiles:[AIProfile]
    var activeID:UUID
    var budget:Double = 0
    var stopWhenOver:Bool? = nil
    mutating func apply(_ p:AIProfile) {
        if let i = profiles.firstIndex(where:{$0.id == p.id}) {
            if profiles[i] != p { detach(p.id) }
            profiles[i] = p
        } else { profiles.append(p) }
        activeID = p.id
    }
    mutating func detach(_ id:UUID) {
        for i in profiles.indices where profiles[i].fallback == id { profiles[i].fallback = nil }
    }
}
struct AIBill: Codable {
    var total = 0.0, unknown = 0
    static func period(_ date:Date = Date()) -> String {
        let c = Calendar(identifier:.gregorian).dateComponents([.year,.month],from:date)
        return "deskpet.ai.bill.\(c.year ?? 0).\(c.month ?? 0)"
    }
    mutating func record(_ u:AIUsage,profile p:AIProfile) {
        if let cost = u.cost, cost.isFinite, cost >= 0, (total + cost).isFinite { total += cost }
        else if let x = p.inputRate, let y = p.outputRate,let i = u.input,let o = u.output,i >= 0,o >= 0 {
            total += (Double(i)*x + Double(o)*y)/1_000_000
        } else { unknown += 1 }
    }
    func warning(budget:Double) -> Bool { budget > 0 && total >= budget * 0.8 }
}
struct AIHistory {
    private var byProfile:[String:[(String,String)]] = [:]
    private func key(_ p:AIProfile) -> String { AIPolicy.account(p) + ":" + p.model }
    func turns(_ p:AIProfile) -> [(String,String)] { Array((byProfile[key(p)] ?? []).suffix(max(0,min(10,p.history)))) }
    mutating func append(_ input:String,_ output:String,to p:AIProfile) {
        byProfile[key(p)] = Array((turns(p) + [(input,output)]).suffix(max(0,min(10,p.history))))
    }
    mutating func clear(_ id:UUID) { byProfile = byProfile.filter { !$0.key.hasPrefix(id.uuidString + ":") } }
}
