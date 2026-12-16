import AppKit
import SwiftUI
var failed = 0
func check(_ c: Bool, _ m: String) { if !c { failed += 1; print("FAIL: \(m)") } else { print("ok: \(m)") } }
// ロジック
check(AISettingsLogic.budgetState(budget: 0, spend: 50) == .off, "予算0は無効")
check(AISettingsLogic.budgetState(budget: 10, spend: 7.9) == .ok, "80%未満")
check(AISettingsLogic.budgetState(budget: 10, spend: 8) == .warn, "80%で警告")
check(AISettingsLogic.budgetState(budget: 10, spend: 10) == .over, "100%で超過")
check(AISettingsLogic.ratio(budget: 10, spend: 25) == 1 && AISettingsLogic.ratio(budget: 0, spend: 1) == 0, "割合は0...1")
check(AISettingsLogic.parseRate("") == .some(nil), "空欄は未設定")
check(AISettingsLogic.parseRate("0.15") == .some(0.15), "料金の解析")
check(AISettingsLogic.parseRate("abc") == nil && AISettingsLogic.parseRate("-1") == nil, "不正な料金は無視")
check(AISettingsLogic.clampPersona(String(repeating: "あ", count: 600)).count == 500, "口調は500文字")
var p = AIProfile(); p.provider = .custom; p.base = "https://example.com/v1"
check(AISettingsLogic.keyMode(p) == .optional, "customのHTTPSは鍵任意")
p.base = "http://127.0.0.1:1234/v1"
check(AISettingsLogic.keyMode(p) == .localOnly, "HTTPは鍵不可")
p.provider = .openAI; p.base = AIProvider.openAI.base
check(AISettingsLogic.keyMode(p) == .required, "クラウドは鍵必須")
p.provider = .lmStudio; p.base = AIProvider.lmStudio.base
check(AISettingsLogic.keyMode(p) == .localOnly, "LM StudioのHTTPは鍵不可")
var remote = AIProfile(); remote.provider = .custom; remote.base = "https://example.org/v1"
check(!AISettingsLogic.canSend(remote), "外部の自動選択を禁止")
check(AISettingsLogic.canSend(AIProfile()) == true, "ローカルは空モデルも可")
var c = AIProfile(); c.provider = .openAI; c.base = AIProvider.openAI.base
check(AISettingsLogic.canSend(c) == false, "クラウド空モデルは送信不可")
// 思考設定
var nv = AIProfile(); nv.provider = .nvidia; nv.base = AIProvider.nvidia.base; nv.maxTokens = 512
check(AISettingsLogic.thinking(nv) == .auto, "既定は任せる")
AISettingsLogic.setThinking(.on, &nv)
check(nv.thinking == true && nv.reasoningBudget == 1024 && nv.maxTokens == 2048, "オンで予算 1024・上限は返事の余裕を足す \(nv.maxTokens)")
check((try? nv.validated()) != nil, "オン直後の状態は保存できる")
AISettingsLogic.setMaxTokens(512, &nv)
check(nv.maxTokens == 512 && nv.reasoningBudget == 448 && (try? nv.validated()) != nil, "上限を下げると予算が追従")
AISettingsLogic.setBudget(99999, &nv); check(nv.reasoningBudget == 448, "予算は上限-64 まで")
AISettingsLogic.setBudget(1, &nv); check(nv.reasoningBudget == 64, "予算は 64 以上")
AISettingsLogic.setMaxTokens(999999, &nv); check(nv.maxTokens == 16384, "上限は NVIDIA で 16384")
AISettingsLogic.setMaxTokens(64, &nv); check(nv.maxTokens == 128 && nv.reasoningBudget == 64 && (try? nv.validated()) != nil, "思考オンの下限は 128")
AISettingsLogic.setThinking(.off, &nv); check(nv.thinking == false && nv.reasoningBudget == nil, "オフは予算を消す")
AISettingsLogic.setThinking(.auto, &nv); check(nv.thinking == nil, "任せるは nil")
var gp = AIProfile(); gp.provider = .groq; AISettingsLogic.setMaxTokens(99999, &gp); check(gp.maxTokens == 4096, "他は 4096 のまま")
check(AISettingsLogic.tokenChoices(upTo: 4096, current: 300) == [256, 300, 512, 1024, 2048, 4096], "選択肢は上限以下+現在値")
// 描画
let hub = AIHub()
var other = AIProfile(); other.name = "クラウド"; other.provider = .openAI; other.base = AIProvider.openAI.base; other.model = "gpt-x"; other.inputRate = 0.15
hub.profiles.append(other); hub.models = [AIModel(id: "gpt-x", inputRate: 0.15, outputRate: 0.6)]
hub.budget = 10; hub.spend = 8.5; hub.unknown = 2; hub.status = "接続できました"
func render(_ dark: Bool, _ name: String) -> Double {
    let v = ScrollView { VStack(alignment: .leading) { AISettings(hub: hub) }.padding(26).frame(width: 562) }
        .background(LinearGradient(colors: Pal(dark: dark).contentBG, startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, dark ? .dark : .light)
    let host = NSHostingView(rootView: v)
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 1700), styleMask: [.borderless], backing: .buffered, defer: false)
    w.contentView = host; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    host.frame = NSRect(x: 0, y: 0, width: 560, height: 1700)
    host.layoutSubtreeIfNeeded(); RunLoop.current.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()
    guard let r = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 0 }
    host.cacheDisplay(in: host.bounds, to: r)
    let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/\(name).png"))
    var sum = 0.0, sq = 0.0, n = 0.0
    for y in stride(from: 0, to: r.pixelsHigh, by: 5) { for x in stride(from: 0, to: r.pixelsWide, by: 5) {
        guard let c = r.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        let l = Double(c.redComponent + c.greenComponent + c.blueComponent) / 3; sum += l; sq += l * l; n += 1 } }
    let m = sum / n; return (sq / n - m * m).squareRoot()
}
check(render(false, "ai_light") > 0.03, "ライト描画に内容がある")
check(render(true, "ai_dark") > 0.03, "ダーク描画に内容がある")
hub.draft = other; check(render(false, "ai_cloud") > 0.03, "クラウド編集中の描画")
nv.thinking = true; nv.reasoningBudget = 1024; nv.maxTokens = 2048; nv.name = "NVIDIA"; nv.model = "nvidia/nemotron-3.5-lightning-30b-a3b"
hub.draft = nv; check(render(false, "ai_nvidia") > 0.03, "NVIDIA(思考オン)の描画")
// 操作の配線
AISettingsLogic.apply(.fetch, hub); AISettingsLogic.apply(.test, hub); AISettingsLogic.apply(.save, hub); AISettingsLogic.apply(.provider(.groq), hub)
check(hub.calls == ["fetch", "test", "save", "provider"], "操作が親のメソッドへ届く")
check(hub.draft.base == AIProvider.groq.base, "プロバイダ変更は専用メソッド経由")
print(failed == 0 ? "ALL OK" : "FAILED \(failed)"); exit(failed == 0 ? 0 : 1)
