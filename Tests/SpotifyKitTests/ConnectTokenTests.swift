import Foundation
import Testing
@testable import SpotifyKit

let fakeTokenBody = String(repeating: "fakeTokenPart_1.-", count: 8)

@Suite struct ConnectTokenTests {
    @Test(arguments: [
        (fakeTokenBody, fakeTokenBody),
        ("Bearer " + fakeTokenBody, fakeTokenBody),
        ("bearer   " + fakeTokenBody + "\n", fakeTokenBody),
        ("  \(fakeTokenBody.prefix(50)) \t \(fakeTokenBody.dropFirst(50))  ", fakeTokenBody),
        (String(repeating: "a", count: 100), String(repeating: "a", count: 100)),
        (String(repeating: "a", count: 1000), String(repeating: "a", count: 1000)),
    ])
    func acceptsAndNormalizes(pasted: String, expected: String) throws {
        #expect(try ConnectToken(pasted: pasted).rawValue == expected)
    }

    @Test(arguments: [
        ("", ConnectTokenError.badLength(0)),
        ("Bearer ", .badLength(0)),
        (String(repeating: "a", count: 99), .badLength(99)),
        (String(repeating: "a", count: 1001), .badLength(1001)),
        (String(repeating: "a", count: 120) + "=", .invalidCharacters),
        (String(repeating: "a", count: 120) + "/", .invalidCharacters),
        (String(repeating: "a", count: 120) + "é", .invalidCharacters),
        (String(repeating: "a", count: 120) + "\"", .invalidCharacters),
        ("Bearer: " + String(repeating: "a", count: 120), .invalidCharacters),
    ])
    func rejectsMalformed(pasted: String, expected: ConnectTokenError) {
        #expect(throws: expected) { try ConnectToken(pasted: pasted) }
    }

    @Test func neverRevealsTheValue() throws {
        let token = try ConnectToken(pasted: fakeTokenBody)
        let renderings = [
            String(describing: token),
            token.debugDescription,
            "\(token)",
            String(reflecting: token),
            String(describing: [token]),
            String(describing: Optional(token)),
            { var out = ""; dump(token, to: &out); return out }(),
        ]
        for text in renderings {
            #expect(!text.contains(fakeTokenBody))
            #expect(!text.contains(String(fakeTokenBody.prefix(20))))
        }
        #expect(token.description == "Bearer <redacted>")
    }

    @Test func errorsNeverRevealTheValue() async throws {
        let token = try ConnectToken(pasted: fakeTokenBody)
        let errors: [any Error] = [
            WebTokenProviderError.notConfigured,
            WebTokenProviderError.expired,
            ConnectTokenError.invalidCharacters,
            ConnectTokenError.badLength(5),
        ]
        for error in errors {
            #expect(!error.localizedDescription.contains(fakeTokenBody))
            #expect(!"\(error)".contains(fakeTokenBody))
        }
        let outcome = ConnectTransferOutcome.networkError(ConnectTransfer.redact("failed with Bearer \(token.rawValue) in url"))
        #expect(!"\(outcome)".contains(fakeTokenBody))
        #expect("\(outcome)".contains("Bearer <redacted>"))
    }
}
