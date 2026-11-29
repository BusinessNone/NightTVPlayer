import Foundation
#if canImport(Security)
import Security
#endif

public enum TokenKind: String, Sendable, CaseIterable {
    /// The owner's plex.tv account token (FR-1). Used only to list and switch Home users.
    case account
    /// The Night TV Home user's plex.tv token (FR-2).
    case homeUser
}

public protocol TokenStore: Sendable {
    func token(_ kind: TokenKind) -> String?
    func setToken(_ token: String?, for kind: TokenKind)
}

extension TokenStore {
    /// Sign out (FR-4): forget every token. Starred shows live in `SettingsStore` and survive.
    public func removeAll() {
        for kind in TokenKind.allCases { setToken(nil, for: kind) }
    }
}

/// For tests and previews.
public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private var tokens: [TokenKind: String] = [:]
    private let lock = NSLock()

    public init(_ tokens: [TokenKind: String] = [:]) {
        self.tokens = tokens
    }

    public func token(_ kind: TokenKind) -> String? {
        lock.withLock { tokens[kind] }
    }

    public func setToken(_ token: String?, for kind: TokenKind) {
        lock.withLock { tokens[kind] = token }
    }
}

#if canImport(Security)
/// Keychain-backed store used by the app. Not exercised by the Linux test run.
public struct KeychainTokenStore: TokenStore {
    private let service: String

    public init(service: String = "com.nighttv.plex") {
        self.service = service
    }

    private func query(_ kind: TokenKind) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue,
        ]
    }

    public func token(_ kind: TokenKind) -> String? {
        var q = query(kind)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setToken(_ token: String?, for kind: TokenKind) {
        guard let token, let data = token.data(using: .utf8) else {
            SecItemDelete(query(kind) as CFDictionary)
            return
        }
        let update = [kSecValueData as String: data]
        if SecItemUpdate(query(kind) as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var q = query(kind)
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
#endif
