import Foundation
import Security

public protocol WebTokenProvider: Sendable {
    func token() async throws -> ConnectToken
}

public enum WebTokenProviderError: Error, Equatable, Sendable, CustomStringConvertible {
    case notConfigured
    case expired

    public var description: String {
        switch self {
        case .notConfigured: "no web token configured, run: spike spotify web-token set"
        case .expired: "web token rejected, paste a fresh one with: spike spotify web-token set"
        }
    }
}

public struct KeychainWebTokenProvider: WebTokenProvider {
    public static let defaultService = "com.nicolasthiry.sonos-switch"
    public static let defaultAccount = "spotify-web-token"

    private let service: String
    private let account: String

    public init(service: String = KeychainWebTokenProvider.defaultService, account: String = KeychainWebTokenProvider.defaultAccount) {
        self.service = service
        self.account = account
    }

    public func token() async throws -> ConnectToken {
        guard let token = try load() else { throw WebTokenProviderError.notConfigured }
        return token
    }

    public func load() throws -> ConnectToken? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data,
                  let text = String(data: data, encoding: .utf8)
            else { throw SpotifyError.keychain(status: errSecInternalError) }
            return try? ConnectToken(pasted: text)
        case errSecItemNotFound:
            return nil
        default:
            throw SpotifyError.keychain(status: status)
        }
    }

    public func save(_ token: ConnectToken) throws {
        let data = Data(token.rawValue.utf8)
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

public struct InMemoryWebTokenProvider: WebTokenProvider {
    private let stored: ConnectToken?

    public init(_ token: ConnectToken?) {
        stored = token
    }

    public func token() async throws -> ConnectToken {
        guard let stored else { throw WebTokenProviderError.notConfigured }
        return stored
    }
}
