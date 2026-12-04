import Foundation
import Network
import Testing
@testable import SpotifyKit

private func freePort() throws -> UInt16 {
    let listener = try NWListener(using: .tcp, on: .any)
    let semaphore = DispatchSemaphore(value: 0)
    listener.stateUpdateHandler = { if case .ready = $0 { semaphore.signal() } }
    listener.newConnectionHandler = { _ in }
    listener.start(queue: .global())
    semaphore.wait()
    let port = listener.port!.rawValue
    listener.cancel()
    return port
}

private func get(_ port: UInt16, _ path: String) async throws -> (Int, String) {
    let url = URL(string: "http://127.0.0.1:\(port)\(path)")!
    let (data, response) = try await URLSession(configuration: .ephemeral).data(from: url)
    return ((response as! HTTPURLResponse).statusCode, String(decoding: data, as: UTF8.self))
}

private func started(state: String = "S") async throws -> (LoopbackCallbackServer, UInt16) {
    let port = try freePort()
    let server = LoopbackCallbackServer(port: port, expectedState: state)
    _ = try await server.start()
    return (server, port)
}

@Test func successReturnsCode() async throws {
    let (server, port) = try await started()
    let code = Task { try await server.awaitCode(timeout: .seconds(10)) }
    let (status, body) = try await get(port, "/callback?code=abc%2B1&state=S")
    #expect(status == 200)
    #expect(body.contains("close this tab"))
    #expect(try await code.value == "abc+1")
}

@Test func stateMismatchIsRejectedAndServerKeepsWaiting() async throws {
    let (server, port) = try await started()
    let code = Task { try await server.awaitCode(timeout: .seconds(10)) }
    let (badStatus, _) = try await get(port, "/callback?code=evil&state=WRONG")
    #expect(badStatus == 400)
    let (goodStatus, _) = try await get(port, "/callback?code=good&state=S")
    #expect(goodStatus == 200)
    #expect(try await code.value == "good")
}

@Test func missingStateIsRejected() async throws {
    let (server, port) = try await started()
    let code = Task { try await server.awaitCode(timeout: .seconds(10)) }
    let (status, _) = try await get(port, "/callback?code=x")
    #expect(status == 400)
    _ = try await get(port, "/callback?code=ok&state=S")
    #expect(try await code.value == "ok")
}

@Test func errorParamIsSurfaced() async throws {
    let (server, port) = try await started()
    let code = Task { try await server.awaitCode(timeout: .seconds(10)) }
    _ = try await get(port, "/callback?error=access_denied&state=S")
    await #expect(throws: SpotifyError.callbackError("access_denied")) { try await code.value }
}

@Test func otherPathsAreNotFound() async throws {
    let (server, port) = try await started()
    let code = Task { try await server.awaitCode(timeout: .seconds(10)) }
    let (status, _) = try await get(port, "/favicon.ico")
    #expect(status == 404)
    _ = try await get(port, "/callback?code=ok&state=S")
    #expect(try await code.value == "ok")
}

@Test func timeoutThrows() async throws {
    let (server, _) = try await started()
    await #expect(throws: SpotifyError.callbackTimeout) {
        try await server.awaitCode(timeout: .milliseconds(200))
    }
}

@Test func portInUseIsReported() async throws {
    let (_, port) = try await started()
    let second = LoopbackCallbackServer(port: port, expectedState: "S")
    await #expect(throws: SpotifyError.portInUse(port)) { _ = try await second.start() }
}

@Test(arguments: [
    ("GET /callback?code=c&state=S HTTP/1.1", LoopbackCallbackServer.Decision.code("c")),
    ("GET /callback?error=denied&state=S HTTP/1.1", .failure("denied")),
    ("GET /callback?code=c&state=X HTTP/1.1", .reject(status: 400, reason: "state mismatch")),
    ("GET /callback?state=S HTTP/1.1", .reject(status: 400, reason: "missing code")),
    ("POST /callback?code=c&state=S HTTP/1.1", .reject(status: 405, reason: "method not allowed")),
    ("GET /other HTTP/1.1", .reject(status: 404, reason: "not found")),
])
func decideClassifiesRequests(line: String, expected: LoopbackCallbackServer.Decision) {
    #expect(LoopbackCallbackServer.decide(requestLine: line, expectedState: "S") == expected)
}
