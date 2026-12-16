// 合図の通り道を聞いて、届いた合図を 1 行ずつ出す（確認用）。引数: 通り道の名前 待つ秒数
// 出力: ready → 届くたびに「kind|session|text」→ 最後に end
import Foundation
let name = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
let secs = CommandLine.arguments.count > 2 ? Double(CommandLine.arguments[2]) ?? 5 : 5
guard name.hasPrefix("jp.ryo.deskpet.probe.") else { print("NG 名前は jp.ryo.deskpet.probe. で始める"); exit(2) }
DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil, queue: .main) { n in
    let i = n.userInfo ?? [:]
    print("\(i["kind"] ?? "?")|\(i["session"] ?? "?")|\(i["text"] ?? "")"); fflush(stdout)
}
// 本物の通り道にも耳を当てる（聞くだけ）。試験の合図が本物に漏れていないことを確かめるため、届いたら「REAL:」を付けて出す
DistributedNotificationCenter.default().addObserver(forName: Notification.Name("jp.ryo.deskpet.signal"), object: nil, queue: .main) { n in
    let i = n.userInfo ?? [:]
    print("REAL:\(i["kind"] ?? "?")|\(i["session"] ?? "?")|\(i["text"] ?? "")"); fflush(stdout)
}
print("ready"); fflush(stdout)
RunLoop.main.run(until: Date().addingTimeInterval(secs))
print("end")
