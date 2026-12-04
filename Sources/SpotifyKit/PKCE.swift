import CryptoKit
import Foundation

public struct PKCE: Sendable, Equatable {
    public let verifier: String
    public let challenge: String

    private static let unreserved = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    public static func generate<G: RandomNumberGenerator>(using generator: inout G) -> PKCE {
        let verifier = randomString(length: 64, using: &generator)
        return PKCE(verifier: verifier, challenge: challenge(for: verifier))
    }

    public static func generate() -> PKCE {
        var generator = SystemRandomNumberGenerator()
        return generate(using: &generator)
    }

    public static func randomString<G: RandomNumberGenerator>(length: Int, using generator: inout G) -> String {
        String((0..<length).map { _ in unreserved.randomElement(using: &generator)! })
    }

    public static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }
}
