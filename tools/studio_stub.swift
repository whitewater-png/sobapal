// Studio テスト用の App 代役（Sources には入れない）
import AppKit
enum ChatLogic {
    static func tidy(_ text:String) -> String { text }
    static let defaultBase = "http://127.0.0.1:1234/v1"
    static func validateBase(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        guard let c = URLComponents(string: t), let s = c.scheme?.lowercased(), s == "http" || s == "https", c.host?.isEmpty == false else { return nil }
        return t
    }
}
enum CharacterNames {
    static func isSafe(_ name: String) -> Bool { !name.isEmpty && !name.contains("/") && !name.contains("..") && !name.hasPrefix(".") }
    static func list(_ names: [String]) -> [String] { names.filter { isSafe($0) && ["webp", "png"].contains(($0 as NSString).pathExtension.lowercased()) }.sorted() }
    static func title(_ file: String) -> String { (file as NSString).deletingPathExtension }
}
final class Flag { var enabled: Bool; var holding = false; init(_ b: Bool) { enabled = b } }
final class BubbleStub { func say(_ text: String, near pet: NSRect, hold: TimeInterval? = nil, lock: Bool = false) {} }
final class App: NSObject {
    let defaults = UserDefaults.standard
    var gazeOn = true, chatty = true, overlay = false
    let perch = Flag(false), macWatch = Flag(true), signals = Flag(true), autoWatch = Flag(false), quiet = Flag(true), away = Flag(true), calendar = Flag(false)
    var inBundle = false, installed = false
    let bubble = BubbleStub()
    var petFrame = NSRect.zero
    var petScreen: NSScreen? { NSScreen.screens.first }
    func reloadSheet(_ url: URL) -> Bool { true }
    func speak(_ text: String, hold: TimeInterval? = nil, lock: Bool = false) {}
    func line(_ key: String, _ fallback: String) -> String { fallback }
    func openChat() {}
    @objc func toggleGaze() { gazeOn.toggle() }
    @objc func toggleChat() { chatty.toggle() }
    @objc func toggleOverlay() { overlay.toggle() }
    @objc func togglePerch() { perch.enabled.toggle() }
    @objc func toggleMacWatch() { macWatch.enabled.toggle() }
    @objc func toggleSignals() { signals.enabled.toggle() }
    @objc func toggleAutoWatch() { autoWatch.enabled.toggle() }
    @objc func toggleQuiet() { quiet.enabled.toggle() }
    @objc func toggleAway() { away.enabled.toggle() }
    @objc func toggleCalendar() { calendar.enabled.toggle() }
    @objc func toggleLogin() {}
}
