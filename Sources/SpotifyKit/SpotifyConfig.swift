import Foundation

public struct SpotifyConfig: Sendable, Equatable {
    public let clientID: String
    public let redirectPort: UInt16

    public init(clientID: String, redirectPort: UInt16) {
        self.clientID = clientID
        self.redirectPort = redirectPort
    }

    public var redirectURI: String {
        "http://127.0.0.1:\(redirectPort)/callback"
    }

    public static var defaultURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appending(path: ".config/sonos-switch/config.json")
    }

    public static func load(from url: URL = SpotifyConfig.defaultURL) throws -> SpotifyConfig {
        guard let data = try? Data(contentsOf: url) else {
            throw SpotifyError.configMissing(path: url.path)
        }
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw SpotifyError.configInvalid(path: url.path, reason: "expected spotifyClientID (string) and spotifyRedirectPort (integer)")
        }
        guard !file.spotifyClientID.isEmpty else {
            throw SpotifyError.configInvalid(path: url.path, reason: "spotifyClientID is empty")
        }
        guard let port = UInt16(exactly: file.spotifyRedirectPort), port > 0 else {
            throw SpotifyError.configInvalid(path: url.path, reason: "spotifyRedirectPort must be 1-65535")
        }
        return SpotifyConfig(clientID: file.spotifyClientID, redirectPort: port)
    }

    private struct File: Decodable {
        let spotifyClientID: String
        let spotifyRedirectPort: Int
    }
}
