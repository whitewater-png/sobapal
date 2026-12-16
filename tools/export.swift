import Foundation
@main struct ExportChecks {
 static func main() {
 var j = FinishJudge()
 for x in [0,0,0,0,0,8,8,9,9,9] as [UInt64] { if j.feed(x) != .waiting {print("FAIL premature completion",x);exit(1)} }
 if j.feed(9) != .finished || j.feed(nil) != .vanished {exit(2)}
 if AWRule.match(base:"Adobe Premiere Pro 2026",args:nil,extra:[])?.isApp != true { print("FAIL Premiere");exit(3) }
 print("OK export")
 }
}
