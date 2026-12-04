import Foundation

public enum SpotifyOAuth {
    public static let scopes = ["user-read-playback-state", "user-modify-playback-state", "user-read-currently-playing", "user-read-private"]
    public static let expiryMargin: TimeInterval = 60
    public static let proactiveLead: TimeInterval = 300

    private static let authorizeEndpoint = "https://accounts.spotify.com/authorize"
    private static let tokenEndpoint = URL(string: "https://accounts.spotify.com/api/token")!

    public static func authorizeURL(clientID: String, redirectURI: String, challenge: String, state: String) -> URL {
        let query = formEncode([
            ("response_type", "code"),
            ("client_id", clientID),
            ("redirect_uri", redirectURI),
            ("code_challenge_method", "S256"),
            ("code_challenge", challenge),
            ("state", state),
            ("scope", scopes.joined(separator: " ")),
        ])
        return URL(string: "\(authorizeEndpoint)?\(query)")!
    }

    public static func codeExchangeRequest(clientID: String, redirectURI: String, code: String, verifier: String) -> URLRequest {
        tokenRequest([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", redirectURI),
            ("client_id", clientID),
            ("code_verifier", verifier),
        ])
    }

    public static func refreshRequest(clientID: String, refreshToken: String) -> URLRequest {
        tokenRequest([
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("client_id", clientID),
        ])
    }

    public static func parseTokens(data: Data, status: Int, now: Date, previousRefreshToken: String? = nil) throws -> SpotifyTokens {
        guard status == 200 else {
            let error = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "unknown"
            if error == "invalid_grant" { throw SpotifyError.invalidGrant }
            throw SpotifyError.tokenRequestFailed(status: status, error: error)
        }
        guard let body = try? JSONDecoder().decode(TokenBody.self, from: data),
              let refreshToken = body.refresh_token ?? previousRefreshToken
        else { throw SpotifyError.malformedResponse }
        return SpotifyTokens(
            accessToken: body.access_token,
            refreshToken: refreshToken,
            expiresAt: now.addingTimeInterval(TimeInterval(body.expires_in))
        )
    }

    public static func nextRefreshDelay(tokens: SpotifyTokens, now: Date) -> TimeInterval {
        max(0, tokens.expiresAt.timeIntervalSince(now) - proactiveLead)
    }

    static func formEncode(_ pairs: [(String, String)]) -> String {
        pairs.map { "\(percentEncode($0.0))=\(percentEncode($0.1))" }.joined(separator: "&")
    }

    private static func percentEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved)!
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func tokenRequest(_ pairs: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncode(pairs).utf8)
        return request
    }

    private struct TokenBody: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
    }

    private struct ErrorBody: Decodable {
        let error: String
    }
}
