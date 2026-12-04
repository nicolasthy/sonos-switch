import Foundation
import Testing
@testable import SpotifyKit

@Test func keychainRoundTrip() throws {
    let store = KeychainTokenStore(service: "com.nicolasthiry.sonos-switch.tests.\(UUID().uuidString)", account: "spotify")
    defer { try? store.clear() }

    #expect(try store.load() == nil)

    let first = SpotifyTokens(accessToken: "a1", refreshToken: "r1", expiresAt: Date(timeIntervalSince1970: 2_000_000))
    try store.save(first)
    #expect(try store.load() == first)

    let second = SpotifyTokens(accessToken: "a2", refreshToken: "r2", expiresAt: Date(timeIntervalSince1970: 3_000_000))
    try store.save(second)
    #expect(try store.load() == second)

    try store.clear()
    #expect(try store.load() == nil)
    try store.clear()
}
