import AppKit
@main struct WorkspaceTests {
 static func main() {
 _ = NSApplication.shared
 let pet = App()
 let menu = NSMenu(); pet.drop.fillJobs(menu)
 precondition(menu.items.isEmpty)
 let url = URL(fileURLWithPath:"/tmp/placeholder.mov")
 pet.drop.rememberExport(url); pet.drop.rememberExport(url)
 pet.drop.fillJobs(menu)
 precondition(menu.items.count == 1 && menu.items.first?.submenu?.items.map(\.title) == ["Finder で表示", "ファイル情報を見る", "QuickTime Player で開く"])
 let view = BubbleView(frame:.zero)
 UserDefaults.standard.register(defaults:["bubbleFont":19.0])
 _ = view.layout("お知らせ")
 precondition(view.label.font?.pointSize == 19)
 let tasks = NSMenu(); pet.autoWatch.fillJobs(tasks)
 precondition(tasks.items.isEmpty)
 let main = pet.makeMenu()
 precondition(main.items.contains { $0.title == "設定…" && $0.keyEquivalent == "," })
 precondition(!main.items.contains { $0.title == "マウスを目で追う" })
 pet.installEditingCommands()
 let editCommands = NSApp.mainMenu?.items.compactMap { $0.submenu }.flatMap { $0.items } ?? []
 precondition(editCommands.contains { $0.keyEquivalent == "v" && $0.action == #selector(NSText.paste(_:)) })
 print("OK workspace")
 }
}
