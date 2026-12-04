import Foundation
import Testing
@testable import SpotifyKit

private let getInfoFixture = """
{"status":101,"statusString":"OK","spotifyError":0,"version":"2.9.0","deviceID":"0123456789abcdef0123456789abcdef01234567","publicKey":"fake","deviceType":"SPEAKER","libraryVersion":"3.205.205-gfake","groupStatus":"NONE","modelDisplayName":"Play:3","brandDisplayName":"Sonos","remoteName":"Fake Room","activeUser":""}
"""

@Test func cPathComesFromTXTRecord() {
    #expect(ConnectEndpoint.path(fromTXT: ["CPath": "/spotifyzc", "VERSION": "1"]) == "/spotifyzc")
    #expect(ConnectEndpoint.path(fromTXT: ["cpath": "zc"]) == "/zc")
}

@Test func missingOrEmptyCPathFallsBackToRoot() {
    #expect(ConnectEndpoint.path(fromTXT: [:]) == "/")
    #expect(ConnectEndpoint.path(fromTXT: ["CPath": ""]) == "/")
}

@Test func infoURLCombinesHostPortPath() {
    let endpoint = ConnectEndpoint(host: "192.168.1.16", port: 1400, path: "/spotifyzc")
    #expect(endpoint.infoURL?.absoluteString == "http://192.168.1.16:1400/spotifyzc?action=getInfo")
}

@Test func getInfoDecodesAndHidesActiveUser() throws {
    let info = try ConnectInfo.parse(Data(getInfoFixture.utf8))
    #expect(info.deviceID == "0123456789abcdef0123456789abcdef01234567")
    #expect(info.remoteName == "Fake Room")
    #expect(info.brandDisplayName == "Sonos")
    #expect(!info.hasActiveUser)
}

@Test func getInfoWithActiveUserReportsPresence() throws {
    let body = #"{"deviceID":"abc","activeUser":"someone"}"#
    #expect(try ConnectInfo.parse(Data(body.utf8)).hasActiveUser)
}

@Test func getInfoWithoutDeviceIDIsMalformed() {
    #expect(throws: SpotifyError.malformedResponse) { try ConnectInfo.parse(Data(#"{"status":101}"#.utf8)) }
}

@Test func fetchRequestsGetInfoAndRejectsNon200() async throws {
    let endpoint = ConnectEndpoint(host: "10.0.0.2", port: 1400, path: "/zc")
    let info = try await ConnectInfo.fetch(from: endpoint) { request in
        #expect(request.url?.absoluteString == "http://10.0.0.2:1400/zc?action=getInfo")
        return (Data(getInfoFixture.utf8), 200)
    }
    #expect(info.remoteName == "Fake Room")
    await #expect(throws: SpotifyError.apiFailed(status: 500)) {
        try await ConnectInfo.fetch(from: endpoint) { _ in (Data(), 500) }
    }
}

@Test(arguments: [
    (204, "", TransferOutcome.accepted),
    (202, "", .accepted),
    (403, #"{"error":{"status":403,"message":"Restricted device"}}"#, .restricted),
    (403, APIFixtures.premiumRequired, .premiumRequired),
    (403, "", .other),
    (404, #"{"error":{"status":404,"message":"Device not found"}}"#, .deviceNotFound),
    (404, APIFixtures.noActiveDevice, .noActiveDevice),
    (500, "", .other),
])
func transferResponseClassification(status: Int, body: String, expected: TransferOutcome) {
    #expect(TransferResponse(status: status, body: Data(body.utf8)).outcome == expected)
}

@Test func transferResponseExposesMessageAndReason() {
    let response = TransferResponse(status: 404, body: Data(APIFixtures.noActiveDevice.utf8))
    #expect(response.reason == "NO_ACTIVE_DEVICE")
    #expect(response.message == "Player command failed: No active device found")
}

@Test func transferOnceSendsOneRequestAndReturnsFailureWithoutRetry() async throws {
    let calls = Counter()
    let store = MemoryTokenStore(tokens(access: "tok", expiresIn: 3000))
    let refresh = MockTokenServer { MockTokenServer.json(#"{"access_token":"fresh","expires_in":3600}"#) }
    let auth = SpotifyAuth(config: testConfig, store: store, transport: refresh.transport, clock: { epoch })
    let api = SpotifyAPI(auth: auth, transport: { request in
        calls.increment()
        #expect(request.httpMethod == "PUT")
        return APIResponse(data: Data(#"{"error":{"status":403,"message":"Restricted device"}}"#.utf8), status: 403)
    })
    let result = try await api.transferOnce(to: "abc", play: false)
    #expect(result.outcome == .restricted)
    #expect(calls.value == 1)
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
