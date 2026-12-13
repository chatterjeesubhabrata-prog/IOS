import Foundation
import Security

/// Where the session tokens live. The app uses the Keychain; tests use memory.
protocol TokenStore: AnyObject {
    var accessToken: String? { get set }
    var refreshToken: String? { get set }
    func clear()
}

final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var _access: String?
    private var _refresh: String?
    init(access: String? = nil, refresh: String? = nil) { _access = access; _refresh = refresh }
    var accessToken: String? {
        get { lock.withLock { _access } }
        set { lock.withLock { _access = newValue } }
    }
    var refreshToken: String? {
        get { lock.withLock { _refresh } }
        set { lock.withLock { _refresh = newValue } }
    }
    func clear() { lock.withLock { _access = nil; _refresh = nil } }
}

/// Tokens in the iOS Keychain, readable after the first unlock (so background refresh works),
/// never synced to iCloud or restored to another device. The password is never stored.
final class KeychainTokenStore: TokenStore, @unchecked Sendable {
    private let service: String
    private let lock = NSLock()
    private var cache: [String: String?] = [:]

    init(service: String = "com.myenab.app.session") { self.service = service }

    var accessToken: String? {
        get { read("access") }
        set { write("access", newValue) }
    }
    var refreshToken: String? {
        get { read("refresh") }
        set { write("refresh", newValue) }
    }
    func clear() { write("access", nil); write("refresh", nil) }

    private func baseQuery(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func read(_ account: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let cached = cache[account] { return cached }
        var q = baseQuery(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        let value = (status == errSecSuccess) ? (out as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
        cache[account] = .some(value)
        return value
    }

    private func write(_ account: String, _ value: String?) {
        lock.lock(); defer { lock.unlock() }
        cache[account] = .some(value)
        SecItemDelete(baseQuery(account) as CFDictionary)
        guard let value else { return }
        var q = baseQuery(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}
