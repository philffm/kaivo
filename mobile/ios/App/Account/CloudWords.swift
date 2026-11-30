import Foundation
import Security

/// The six words of the cloud library, kept in the iCloud Keychain when the reader wants that: the next Apple device
/// can offer them. The Keychain is end-to-end encrypted by Apple; byPhil never sees the words.
enum CloudWords {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "eu.byphil.kaivo.cloudwords",
         kSecAttrAccount as String: account, kSecAttrSynchronizable as String: true]
    }

    static func read(account: String) -> String? {
        var wanted = query(account)
        wanted[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(wanted as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult
    static func save(_ words: String, account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        var item = query(account)
        item[kSecValueData as String] = Data(words.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func forget(account: String) { SecItemDelete(query(account) as CFDictionary) }
}
