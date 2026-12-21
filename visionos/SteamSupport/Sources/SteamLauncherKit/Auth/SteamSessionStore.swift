import Foundation
import Security

/// A single non-synchronizing login per app. Passwords and one-time codes never enter this store.
public struct SteamSessionStore {
    private let service: String

    public init(service: String) { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "steam-session",
         kSecUseDataProtectionKeychain as String: true]
    }

    // Only explicit logon rejection invalidates a saved token. A directory timeout
    // or a later license request failure does not invalidate authentication.
    public static func invalidatesSession(_ error: Error) -> Bool {
        guard case SteamError.result(let result, "Steam logon") = error else { return false }
        return [.expired, .invalidPassword, .accessDenied, EResult(rawValue: 26)].contains(result)
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public func save(_ credentials: SteamCredentials) throws {
        let values: [String: Any] = [
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: try JSONEncoder().encode(credentials)
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            try check(SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    public func load() throws -> SteamCredentials? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = item as? Data else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(SteamCredentials.self, from: data)
    }

    public func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }
}
