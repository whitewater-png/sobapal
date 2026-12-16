import Foundation
@main struct PolicyTest {
 static func main() throws {
    var a = AIProfile(); a.provider = .openAI; a.base = a.provider.base; a.model = "m"; a.useKey = true
    var b = a; b.id = UUID()
    precondition(AIPolicy.account(a) != AIPolicy.account(b))
    b.id = a.id; b.base = "https://example.org"; precondition(AIPolicy.account(a) != AIPolicy.account(b))
    b.id = UUID(); b.provider = .custom; a.fallback = b.id
    var store = AIStore(profiles:[a,b],activeID:a.id)
    b.model = "other"; store.apply(b); precondition(store.profiles.first?.fallback == nil)
    precondition(!AIPolicy.retry(.auth) && !AIPolicy.retry(.status(400)) && !AIPolicy.retry(.transport) && AIPolicy.retry(.status(503)))
    var bill = AIBill(); a.inputRate = 2; a.outputRate = 8
    bill.record(AIUsage(input:1000,output:500),profile:a); precondition(abs(bill.total-0.006)<0.000001)
    bill.record(AIUsage(cost:0.4),profile:a); precondition(bill.warning(budget:0.5) && !bill.warning(budget:0))
    bill.record(AIUsage(),profile:a); precondition(bill.unknown == 1)
    var memory = AIHistory(); a.history = 1; memory.append("a","b",to:a);memory.append("c","d",to:a)
    precondition(memory.turns(a).count == 1 && memory.turns(b).isEmpty)
    var other = a; other.model = "new";precondition(memory.turns(other).isEmpty)
    print("OK profile isolation, fallback, estimate, budget, history")
 }
}
