import Foundation
import Security

public struct KeychainTokenStore: TokenStore {
    public static let defaultService = "com.nicolasthiry.sonos-switch"
    public static let defaultAccount = "spotify"

    private let service: String
    private let account: String

    public init(service: String = KeychainTokenStore.defaultService, account: String = KeychainTokenStore.defaultAccount) {
        self.service = service
        self.account = account
    }

    public func load() throws -> SpotifyTokens? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw SpotifyError.keychain(status: errSecInternalError) }
            return try? JSONDecoder().decode(SpotifyTokens.self, from: data)
        case errSecItemNotFound:
            return nil
        default:
            throw SpotifyError.keychain(status: status)
        }
    }

    public func save(_ tokens: SpotifyTokens) throws {
        let data = try JSONEncoder().encode(tokens)
        let update = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch update {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var attributes = identity
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let add = SecItemAdd(attributes as CFDictionary, nil)
            guard add == errSecSuccess else { throw SpotifyError.keychain(status: add) }
        default:
            throw SpotifyError.keychain(status: update)
        }
    }

    public func clear() throws {
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SpotifyError.keychain(status: status)
        }
    }

    private var identity: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
