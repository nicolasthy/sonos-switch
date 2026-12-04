import Foundation
import Testing
@testable import SpotifyKit

private final class FakeAPI: @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [APIResponse]
    private var recorded: [URLRequest] = []
    private var slept: [Duration] = []

    init(_ responses: [APIResponse]) {
        self.responses = responses
    }

    var requests: [URLRequest] { lock.withLock { recorded } }
    var sleeps: [Duration] { lock.withLock { slept } }

    var transport: APITransport {
        { [self] request in
            lock.withLock {
                recorded.append(request)
                return responses.removeFirst()
            }
        }
    }

    var sleeper: @Sendable (Duration) async throws -> Void {
        { [self] duration in lock.withLock { slept.append(duration) } }
    }
}

private func response(_ status: Int, _ body: String = "", retryAfter: Int? = nil) -> APIResponse {
    APIResponse(data: Data(body.utf8), status: status, retryAfterSeconds: retryAfter)
}

private struct Rig {
    let api: SpotifyAPI
    let fake: FakeAPI
    let refresh: MockTokenServer
    let store: MemoryTokenStore
}

private func makeRig(_ responses: [APIResponse]) -> Rig {
    let store = MemoryTokenStore(tokens(access: "tok", expiresIn: 3000))
    let refresh = MockTokenServer { MockTokenServer.json(#"{"access_token":"fresh","expires_in":3600}"#) }
    let auth = SpotifyAuth(config: testConfig, store: store, transport: refresh.transport, clock: { epoch })
    let fake = FakeAPI(responses)
    return Rig(api: SpotifyAPI(auth: auth, transport: fake.transport, sleep: fake.sleeper), fake: fake, refresh: refresh, store: store)
}

@Test func devicesSendsBearerGetAndParses() async throws {
    let rig = makeRig([response(200, APIFixtures.devicesMacOnly)])
    let devices = try await rig.api.devices()
    #expect(devices.map(\.name) == ["HH5CYWVCKV"])
    let request = try #require(rig.fake.requests.first)
    #expect(request.httpMethod == "GET")
    #expect(request.url?.absoluteString == "https://api.spotify.com/v1/me/player/devices")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    #expect(request.httpBody == nil)
}

@Test func playerStateRequestsTrackAndEpisode() async throws {
    let rig = makeRig([response(200, APIFixtures.playerEpisode)])
    let state = try await rig.api.playerState()
    #expect(state?.item?.type == "episode")
    #expect(rig.fake.requests.first?.url?.absoluteString == "https://api.spotify.com/v1/me/player?additional_types=track,episode")
}

@Test func playerState204MeansNoActivePlayer() async throws {
    let rig = makeRig([response(204)])
    #expect(try await rig.api.playerState() == nil)
}

@Test func transferSendsPutWithDeviceIDsAndPlay() async throws {
    let rig = makeRig([response(204)])
    try await rig.api.transfer(to: "dev1", play: true)
    let request = try #require(rig.fake.requests.first)
    #expect(request.httpMethod == "PUT")
    #expect(request.url?.absoluteString == "https://api.spotify.com/v1/me/player")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try #require(request.httpBody)
    let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(json["device_ids"] as? [String] == ["dev1"])
    #expect(json["play"] as? Bool == true)
    #expect(json.count == 2)
}

@Test func transferPlayFalseIsEncoded() async throws {
    let rig = makeRig([response(202)])
    try await rig.api.transfer(to: "dev1", play: false)
    let body = try #require(rig.fake.requests.first?.httpBody)
    let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(json["play"] as? Bool == false)
}

@Test func unauthorizedRefreshesOnceThenRetriesWithNewToken() async throws {
    let rig = makeRig([response(401), response(200, APIFixtures.devicesEmpty)])
    #expect(try await rig.api.devices().isEmpty)
    #expect(rig.refresh.requestCount == 1)
    #expect(rig.fake.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer tok", "Bearer fresh"])
}

@Test func unauthorizedTwiceFailsWithoutLooping() async throws {
    let rig = makeRig([response(401), response(401)])
    await #expect(throws: SpotifyError.apiFailed(status: 401)) { try await rig.api.devices() }
    #expect(rig.refresh.requestCount == 1)
    #expect(rig.fake.requests.count == 2)
}

@Test func rateLimitIsHonoredThenRetried() async throws {
    let rig = makeRig([response(429, retryAfter: 2), response(200, APIFixtures.devicesEmpty)])
    #expect(try await rig.api.devices().isEmpty)
    #expect(rig.fake.sleeps == [.seconds(2)])
    #expect(rig.fake.requests.count == 2)
}

@Test func rateLimitWithoutHeaderWaitsOneSecond() async throws {
    let rig = makeRig([response(429), response(200, APIFixtures.devicesEmpty)])
    _ = try await rig.api.devices()
    #expect(rig.fake.sleeps == [.seconds(1)])
}

@Test func rateLimitRetriesAreBounded() async throws {
    let rig = makeRig([response(429, retryAfter: 1), response(429, retryAfter: 1), response(429, retryAfter: 1)])
    await #expect(throws: SpotifyError.rateLimited(retryAfterSeconds: 1)) { try await rig.api.devices() }
    #expect(rig.fake.requests.count == SpotifyAPI.maxRateLimitRetries + 1)
    #expect(rig.fake.sleeps.count == SpotifyAPI.maxRateLimitRetries)
}

@Test func longRetryAfterSurfacesImmediatelyWithSeconds() async throws {
    let rig = makeRig([response(429, retryAfter: 30)])
    await #expect(throws: SpotifyError.rateLimited(retryAfterSeconds: 30)) { try await rig.api.devices() }
    #expect(rig.fake.sleeps.isEmpty)
    #expect(rig.fake.requests.count == 1)
}

@Test func noActiveDeviceIsTyped() async throws {
    let rig = makeRig([response(404, APIFixtures.noActiveDevice)])
    await #expect(throws: SpotifyError.noActiveDevice) { try await rig.api.transfer(to: "x", play: true) }
}

@Test func premiumRequiredIsTyped() async throws {
    let rig = makeRig([response(403, APIFixtures.premiumRequired)])
    await #expect(throws: SpotifyError.premiumRequired) { try await rig.api.transfer(to: "x", play: true) }
}

@Test func otherFailuresKeepTheStatus() async throws {
    let rig = makeRig([response(500, "oops")])
    await #expect(throws: SpotifyError.apiFailed(status: 500)) { try await rig.api.devices() }
    let notFound = makeRig([response(404, "{}")])
    await #expect(throws: SpotifyError.apiFailed(status: 404)) { try await notFound.api.devices() }
}

@Test func malformedDevicesBodyThrows() async throws {
    let rig = makeRig([response(200, "nope")])
    await #expect(throws: SpotifyError.malformedResponse) { try await rig.api.devices() }
}

@Test func signedOutSurfacesNotSignedIn() async throws {
    let fake = FakeAPI([])
    let auth = SpotifyAuth(config: testConfig, store: MemoryTokenStore(), transport: MockTokenServer { MockTokenServer.json("{}") }.transport)
    let api = SpotifyAPI(auth: auth, transport: fake.transport)
    await #expect(throws: SpotifyError.notSignedIn) { try await api.devices() }
    #expect(fake.requests.isEmpty)
}
