import Foundation
import Security

/// Keeps the sign-in tokens in the iPhone's Keychain, on this device only.
struct KeychainStore: SessionStore {
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "cavey.session",
            kSecAttrAccount as String: "supabase",
        ]
    }

    func load() -> AuthSession? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    func save(_ session: AuthSession?) {
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}

extension SupabaseClient {
    static func live() -> SupabaseClient {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        let urlSession = URLSession(configuration: config)
        return SupabaseClient(base: Backend.projectURL, key: Backend.publishableKey, store: KeychainStore()) { request in
            let (data, response) = try await urlSession.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }
}
