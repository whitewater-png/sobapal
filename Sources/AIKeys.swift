import Foundation
import Security
import LocalAuthentication

// No command-line arguments, defaults, pasteboard, Keychain enumeration or synchronisation.
struct AIKeys {
    var service = "jp.ryo.deskpet.ai.v1"
    private func item(_ p:AIProfile) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,
         kSecAttrAccount as String:AIPolicy.account(p), kSecAttrSynchronizable as String:false]
    }
    private func check(_ s:OSStatus) throws {
        if s == errSecItemNotFound { throw AIError.missingKey }
        if s != errSecSuccess { throw AIError.invalid("キーチェーンを操作できませんでした（\(s)）。ロックとアクセス許可をご確認ください。") }
    }
    func contains(_ p:AIProfile) -> Bool {
        guard p.base.hasPrefix("https://") else { return false }
        var q = item(p); q[kSecReturnAttributes as String] = true
        let context = LAContext(); context.interactionNotAllowed = true
        q[kSecUseAuthenticationContext as String] = context
        return SecItemCopyMatching(q as CFDictionary,nil) == errSecSuccess
    }
    func read(_ profile:AIProfile) throws -> String? {
        let p = try profile.validated()
        guard p.useKey else { return nil }
        guard p.base.hasPrefix("https://") else { throw AIError.invalid("鍵には HTTPS が必要です。") }
        var q = item(p); q[kSecReturnData as String] = true
        var result:CFTypeRef?
        try check(SecItemCopyMatching(q as CFDictionary,&result))
        guard let data = result as? Data,let text = String(data:data,encoding:.utf8),!text.isEmpty else { throw AIError.missingKey }
        return text
    }
    func store(_ secret:String,for profile:AIProfile) throws {
        let p = try profile.validated()
        guard p.useKey,p.base.hasPrefix("https://"),!secret.isEmpty,secret.utf8.count <= 8192,
              secret.utf8.allSatisfy({ (33...126).contains($0) }) else { throw AIError.invalid("HTTPS と空白を含まない API キーが必要です。") }
        var q = item(p); let data = Data(secret.utf8)
        q[kSecValueData as String] = data
        q[kSecAttrLabel as String] = "Deskpet • " + p.provider.title + " • " + String(p.id.uuidString.prefix(8))
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let s = SecItemAdd(q as CFDictionary,nil)
        if s == errSecDuplicateItem { try check(SecItemUpdate(item(p) as CFDictionary,[kSecValueData as String:data] as CFDictionary)) }
        else { try check(s) }
    }
    func remove(_ p:AIProfile) throws {
        let s = SecItemDelete(item(p) as CFDictionary)
        if s != errSecItemNotFound { try check(s) }
    }
}
