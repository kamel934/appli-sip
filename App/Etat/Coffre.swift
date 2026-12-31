import Foundation
import Security

/// Les mots de passe des lignes, dans le trousseau de l’iPhone et nulle part ailleurs.
nonisolated enum Coffre {
    private static func base(_ cle: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "lignes", kSecAttrAccount: cle] }
    static func lis(_ cle: String) -> String {
        var q = base(cle), r: CFTypeRef?
        q[kSecReturnData] = true
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
    @discardableResult static func garde(_ cle: String, _ v: String) -> Bool {
        SecItemDelete(base(cle) as CFDictionary)
        guard !v.isEmpty else { return true }
        var q = base(cle)
        q[kSecValueData] = Data(v.utf8)
        // Lisible après le premier déverrouillage, et jamais copié vers un autre appareil.
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
