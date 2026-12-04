import Foundation
import Testing
@testable import SpotifyKit

@Test func authorizeURLContainsEveryParameterEncoded() throws {
    let url = SpotifyOAuth.authorizeURL(clientID: "client 1", redirectURI: "http://127.0.0.1:8888/callback", challenge: "chal-_", state: "st")
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(components.host == "accounts.spotify.com")
    #expect(components.path == "/authorize")
    let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    #expect(items["response_type"] == "code")
    #expect(items["client_id"] == "client 1")
    #expect(items["redirect_uri"] == "http://127.0.0.1:8888/callback")
    #expect(items["code_challenge_method"] == "S256")
    #expect(items["code_challenge"] == "chal-_")
    #expect(items["state"] == "st")
    #expect(items["scope"] == "user-read-playback-state user-modify-playback-state user-read-currently-playing user-read-private")
    #expect(url.absoluteString.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A8888%2Fcallback"))
    #expect(url.absoluteString.contains("scope=user-read-playback-state%20user-modify-playback-state%20user-read-currently-playing%20user-read-private"))
}

@Test func codeExchangeBodyIsFormEncoded() throws {
    let request = SpotifyOAuth.codeExchangeRequest(clientID: "cid", redirectURI: "http://127.0.0.1:8888/callback", code: "a+b/c=", verifier: "ver")
    #expect(request.url?.absoluteString == "https://accounts.spotify.com/api/token")
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
    let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
    #expect(body == "grant_type=authorization_code&code=a%2Bb%2Fc%3D&redirect_uri=http%3A%2F%2F127.0.0.1%3A8888%2Fcallback&client_id=cid&code_verifier=ver")
}

@Test func refreshBodyIsFormEncoded() throws {
    let request = SpotifyOAuth.refreshRequest(clientID: "cid", refreshToken: "r/t")
    let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
    #expect(body == "grant_type=refresh_token&refresh_token=r%2Ft&client_id=cid")
}

@Test func parsesFullTokenResponse() throws {
    let data = Data(#"{"access_token":"A","token_type":"Bearer","expires_in":3600,"refresh_token":"R","scope":"x"}"#.utf8)
    let parsed = try SpotifyOAuth.parseTokens(data: data, status: 200, now: epoch)
    #expect(parsed == tokens(access: "A", refresh: "R", expiresIn: 3600))
}

@Test func refreshResponseWithoutRefreshTokenKeepsOld() throws {
    let data = Data(#"{"access_token":"A2","expires_in":1800}"#.utf8)
    let parsed = try SpotifyOAuth.parseTokens(data: data, status: 200, now: epoch, previousRefreshToken: "old")
    #expect(parsed == tokens(access: "A2", refresh: "old", expiresIn: 1800))
}

@Test func responseWithoutAnyRefreshTokenIsMalformed() {
    let data = Data(#"{"access_token":"A","expires_in":1800}"#.utf8)
    #expect(throws: SpotifyError.malformedResponse) {
        try SpotifyOAuth.parseTokens(data: data, status: 200, now: epoch)
    }
}

@Test func invalidGrantIsDistinguished() {
    let data = Data(#"{"error":"invalid_grant","error_description":"Refresh token revoked"}"#.utf8)
    #expect(throws: SpotifyError.invalidGrant) {
        try SpotifyOAuth.parseTokens(data: data, status: 400, now: epoch)
    }
}

@Test func otherErrorsCarryStatusAndCode() {
    let data = Data(#"{"error":"invalid_client"}"#.utf8)
    #expect(throws: SpotifyError.tokenRequestFailed(status: 400, error: "invalid_client")) {
        try SpotifyOAuth.parseTokens(data: data, status: 400, now: epoch)
    }
}

@Test(arguments: [
    (3600.0, 3300.0),
    (300.0, 0.0),
    (120.0, 0.0),
    (-50.0, 0.0),
])
func nextRefreshDelayLeadsExpiryByFiveMinutes(expiresIn: Double, expected: Double) {
    #expect(SpotifyOAuth.nextRefreshDelay(tokens: tokens(expiresIn: expiresIn), now: epoch) == expected)
}

@Test func nextRefreshDelayShrinksAsClockAdvances() {
    let t = tokens(expiresIn: 3600)
    #expect(SpotifyOAuth.nextRefreshDelay(tokens: t, now: epoch.addingTimeInterval(1000)) == 2300)
}

@Test func parsesProfile() throws {
    let profile = try SpotifyProfile.parse(Data(#"{"id":"u1","display_name":"Nico","product":"premium","extra":1}"#.utf8))
    #expect(profile == SpotifyProfile(id: "u1", displayName: "Nico", product: "premium"))
    #expect(profile.label == "Nico")
    let anonymous = try SpotifyProfile.parse(Data(#"{"id":"u2","display_name":null}"#.utf8))
    #expect(anonymous.label == "u2")
}
