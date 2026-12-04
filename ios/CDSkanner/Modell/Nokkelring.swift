import Foundation
import Security

/// Lagrer API-nøkler i iOS-nøkkelringen (Keychain), ikke i koden eller UserDefaults.
enum Nokkelring {
    private static let tjeneste = "no.olavesen.cdskanner"

    static func les(_ konto: String) -> String {
        let sporring: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tjeneste,
            kSecAttrAccount as String: konto,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var resultat: AnyObject?
        guard SecItemCopyMatching(sporring as CFDictionary, &resultat) == errSecSuccess,
              let data = resultat as? Data,
              let verdi = String(data: data, encoding: .utf8)
        else { return "" }
        return verdi
    }

    static func skriv(_ verdi: String, konto: String) {
        let grunnlag: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tjeneste,
            kSecAttrAccount as String: konto,
        ]
        SecItemDelete(grunnlag as CFDictionary)

        let renset = verdi.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !renset.isEmpty else { return }

        var ny = grunnlag
        ny[kSecValueData as String] = Data(renset.utf8)
        ny[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(ny as CFDictionary, nil)
    }
}
