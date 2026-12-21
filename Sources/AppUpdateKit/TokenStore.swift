import Foundation
#if os(macOS)
import Security
#endif

/// Where an app keeps the GitHub token it reads its releases with while its
/// repository is private: entered once in the app's settings, never in a file
/// or a log.
public protocol TokenStore: Sendable {
    /// One read of the token. Never asks: a read macOS would have asked for is `.refused`.
    func read() -> TokenRead
    /// A token is saved (its attributes only, which macOS never asks for).
    func exists() -> Bool
    func setToken(_ token: String) throws
    func removeToken()
}

public enum TokenRead: Sendable, Equatable {
    case token(String)
    case missing
    /// macOS would have shown its keychain password dialog for this copy: the app
    /// asks for the token to be saved again, and nothing reads it until then.
    case refused(Int32)
}

extension TokenStore {
    public func token() -> String? {
        if case .token(let value) = read() { return value }
        return nil
    }
}

/// A token in memory only: previews, benches, tests and every copy that is not
/// the app's installed release never touch the keychain.
public final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private var value: String?
    private let lock = NSLock()

    public init(_ token: String? = nil) { value = token }
    public func read() -> TokenRead { lock.withLock { value.map(TokenRead.token) ?? .missing } }
    public func exists() -> Bool { lock.withLock { value != nil } }
    public func setToken(_ token: String) throws { lock.withLock { value = token } }
    public func removeToken() { lock.withLock { value = nil } }
}

public enum UpdateTokenText {
    /// What a pasted token looks like once trimmed, or nil when it cannot be a
    /// GitHub token (spaces inside, too short).
    public static func cleaned(_ text: String) -> String? {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.count >= 20, !token.contains(where: \.isWhitespace) else { return nil }
        return token
    }
}

#if os(macOS)
/// The login keychain asks for its password when an app outside an item's access
/// list reads it; with user interaction off it returns errSecInteractionNotAllowed
/// instead. The switch is process-wide, so reads take turns, and a save (which
/// may ask) never runs while a read has interaction off.
public enum KeychainInteraction {
    private static let lock = NSLock()

    public static func withoutDialogs<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        var allowed: DarwinBoolean = true
        SecKeychainGetUserInteractionAllowed(&allowed)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(allowed.boolValue) }
        return body()
    }

    public static func withDialogsAllowed<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

/// One generic password in the login keychain. Each app passes its own service
/// and account, so an item saved by an earlier version keeps being read.
public struct KeychainTokenStore: TokenStore {
    public let service: String
    public let account: String
    public let label: String
    /// `kSecAttrAccessible…` for a newly added item.
    public let accessible: String

    public init(service: String, account: String, label: String,
                accessible: String = kSecAttrAccessibleAfterFirstUnlock as String) {
        self.service = service
        self.account = account
        self.label = label
        self.accessible = accessible
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func read() -> TokenRead {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = KeychainInteraction.withoutDialogs { SecItemCopyMatching(query as CFDictionary, &item) }
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, let token = String(data: data, encoding: .utf8), !token.isEmpty else { return .missing }
            return .token(token)
        case errSecItemNotFound:
            return .missing
        default:
            return .refused(status)  // errSecInteractionNotAllowed: it would have asked
        }
    }

    public func exists() -> Bool {
        var query = query
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        return KeychainInteraction.withoutDialogs { SecItemCopyMatching(query as CFDictionary, &item) } == errSecSuccess
    }

    public func setToken(_ token: String) throws {
        try KeychainInteraction.withDialogsAllowed {
            let data = Data(token.utf8)
            let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if update == errSecSuccess { return }
            if update != errSecItemNotFound { SecItemDelete(query as CFDictionary) }  // an item this copy can't change: replace it
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = label
            item[kSecAttrAccessible as String] = accessible
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(added),
                              userInfo: [NSLocalizedDescriptionKey: "The token could not be saved in the keychain (\(added))."])
            }
        }
    }

    public func removeToken() {
        SecItemDelete(query as CFDictionary)
    }
}
#endif
