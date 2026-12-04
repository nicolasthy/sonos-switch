public enum SpotifyError: Error, Equatable, Sendable {
    case notSignedIn
    case invalidGrant
    case tokenRequestFailed(status: Int, error: String)
    case malformedResponse
    case apiFailed(status: Int)
    case configMissing(path: String)
    case configInvalid(path: String, reason: String)
    case portInUse(UInt16)
    case listenFailed(String)
    case callbackError(String)
    case callbackTimeout
    case keychain(status: Int32)
}

extension SpotifyError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notSignedIn:
            "not signed in, run: spike spotify login"
        case .invalidGrant:
            "Spotify rejected the grant (invalid_grant): authorization code invalid or refresh token revoked"
        case .tokenRequestFailed(let status, let error):
            "token request failed (HTTP \(status): \(error))"
        case .malformedResponse:
            "unexpected response from Spotify"
        case .apiFailed(let status):
            "Spotify API request failed (HTTP \(status))"
        case .configMissing(let path):
            "config not found at \(path), expected {\"spotifyClientID\":\"…\",\"spotifyRedirectPort\":8888}"
        case .configInvalid(let path, let reason):
            "config at \(path) is invalid: \(reason)"
        case .portInUse(let port):
            "port \(port) is already in use, free it or change spotifyRedirectPort"
        case .listenFailed(let reason):
            "callback server failed to start: \(reason)"
        case .callbackError(let error):
            "Spotify authorization failed: \(error)"
        case .callbackTimeout:
            "timed out waiting for the browser callback"
        case .keychain(let status):
            "keychain error \(status)"
        }
    }
}
