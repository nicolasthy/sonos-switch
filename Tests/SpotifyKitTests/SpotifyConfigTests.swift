import Foundation
import Testing
@testable import SpotifyKit

private func write(_ text: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "spotify-config-\(UUID().uuidString).json")
    try Data(text.utf8).write(to: url)
    return url
}

@Test func loadsValidConfig() throws {
    let url = try write(#"{"spotifyClientID":"abc","spotifyRedirectPort":8888}"#)
    defer { try? FileManager.default.removeItem(at: url) }
    let config = try SpotifyConfig.load(from: url)
    #expect(config == SpotifyConfig(clientID: "abc", redirectPort: 8888))
    #expect(config.redirectURI == "http://127.0.0.1:8888/callback")
}

@Test func missingFileThrowsConfigMissing() {
    let url = FileManager.default.temporaryDirectory.appending(path: "nope-\(UUID().uuidString).json")
    #expect(throws: SpotifyError.configMissing(path: url.path)) { try SpotifyConfig.load(from: url) }
}

@Test(arguments: [
    "not json",
    #"{"spotifyClientID":"abc"}"#,
    #"{"spotifyClientID":"","spotifyRedirectPort":8888}"#,
    #"{"spotifyClientID":"abc","spotifyRedirectPort":0}"#,
    #"{"spotifyClientID":"abc","spotifyRedirectPort":70000}"#,
])
func invalidConfigThrowsConfigInvalid(text: String) throws {
    let url = try write(text)
    defer { try? FileManager.default.removeItem(at: url) }
    do {
        _ = try SpotifyConfig.load(from: url)
        Issue.record("expected failure")
    } catch SpotifyError.configInvalid {
    }
}
