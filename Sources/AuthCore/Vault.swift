import Foundation
import Security

public protocol Vault {
    func load() throws -> [OTPAccount]
    func save(_ accounts: [OTPAccount]) throws
}

public final class MemoryVault: Vault {
    private var accounts: [OTPAccount]
    public init(_ accounts: [OTPAccount] = []) { self.accounts = accounts }
    public func load() -> [OTPAccount] { accounts }
    public func save(_ accounts: [OTPAccount]) { self.accounts = accounts }
}

public struct KeychainError: LocalizedError {
    public let status: OSStatus
    public var errorDescription: String? {
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
        return "Keychain error: \(detail) (\(status))"
    }
}

/// Keeps every account in one item in the login Keychain, so nothing
/// secret is ever written to a plain file.
public struct KeychainVault: Vault {
    private let service: String
    public init(service: String = "com.awwthenticator.vault") { self.service = service }

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "accounts"]
    }

    public func load() throws -> [OTPAccount] {
        var request = query
        request[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode([OTPAccount].self, from: data)
    }

    public func save(_ accounts: [OTPAccount]) throws {
        let data = try JSONEncoder().encode(accounts)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData] = data
            item[kSecAttrLabel] = "Awwthenticator accounts"
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func destroy() { SecItemDelete(query as CFDictionary) }
}
