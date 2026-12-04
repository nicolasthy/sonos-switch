import Foundation
import Network

public actor LoopbackCallbackServer {
    enum Decision: Equatable {
        case code(String)
        case failure(String)
        case reject(status: Int, reason: String)
    }

    private let port: UInt16
    private let expectedState: String
    private let queue = DispatchQueue(label: "sonos-switch.loopback-callback")
    private let results: AsyncThrowingStream<String, any Error>
    private let resultsContinuation: AsyncThrowingStream<String, any Error>.Continuation
    private var listener: NWListener?
    private var finished = false

    public init(port: UInt16, expectedState: String) {
        self.port = port
        self.expectedState = expectedState
        (results, resultsContinuation) = AsyncThrowingStream.makeStream()
    }

    public func start() async throws -> UInt16 {
        let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = endpoint
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            throw SpotifyError.listenFailed("\(error)")
        }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            Task { await self?.handle(connection) }
        }
        let requested = port
        let boundPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let gate = ResumeOnce(continuation)
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    gate.resume(.success(listener.port?.rawValue ?? requested))
                case .failed(let error), .waiting(let error):
                    listener.cancel()
                    gate.resume(.failure(Self.startError(error, port: requested)))
                case .setup, .cancelled:
                    break
                @unknown default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        return boundPort
    }

    public func awaitCode(timeout: Duration = .seconds(120)) async throws -> String {
        defer { stop() }
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { [results] in
                for try await code in results { return code }
                throw SpotifyError.callbackTimeout
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw SpotifyError.callbackTimeout
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        resultsContinuation.finish()
    }

    static func decide(requestLine: String, expectedState: String) -> Decision {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else { return .reject(status: 405, reason: "method not allowed") }
        guard let components = URLComponents(string: String(parts[1])), components.path == "/callback" else {
            return .reject(status: 404, reason: "not found")
        }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == expectedState else { return .reject(status: 400, reason: "state mismatch") }
        if let error = value("error") { return .failure(error) }
        guard let code = value("code"), !code.isEmpty else { return .reject(status: 400, reason: "missing code") }
        return .code(code)
    }

    private static func startError(_ error: NWError, port: UInt16) -> SpotifyError {
        if case .posix(let code) = error, code == .EADDRINUSE { return .portInUse(port) }
        return .listenFailed("\(error)")
    }

    private func handle(_ connection: NWConnection) async {
        connection.start(queue: queue)
        defer { connection.cancel() }
        guard let requestLine = await Self.readRequestLine(connection) else { return }
        let decision = finished
            ? Decision.reject(status: 400, reason: "already handled")
            : Self.decide(requestLine: requestLine, expectedState: expectedState)
        await Self.respond(to: connection, decision: decision)
        switch decision {
        case .code(let code):
            finished = true
            resultsContinuation.yield(code)
            resultsContinuation.finish()
        case .failure(let error):
            finished = true
            resultsContinuation.finish(throwing: SpotifyError.callbackError(error))
        case .reject:
            break
        }
    }

    private static func readRequestLine(_ connection: NWConnection) async -> String? {
        var buffer = Data()
        while buffer.count < 16_384 {
            let chunk: (Data?, Bool) = await withCheckedContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
                    continuation.resume(returning: (data, isComplete || error != nil))
                }
            }
            if let data = chunk.0 { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n".utf8)) {
                return String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
            }
            if chunk.1 { return nil }
        }
        return nil
    }

    private static func respond(to connection: NWConnection, decision: Decision) async {
        let (status, title, message): (Int, String, String) = switch decision {
        case .code: (200, "OK", "You can close this tab and return to the terminal.")
        case .failure: (400, "Bad Request", "Authorization failed. You can close this tab.")
        case .reject(let status, let reason): (status, "Rejected", reason)
        }
        let body = "<!doctype html><html><body><p>\(message)</p></body></html>"
        let head = "HTTP/1.1 \(status) \(title)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in
                continuation.resume()
            })
        }
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UInt16, any Error>?

    init(_ continuation: CheckedContinuation<UInt16, any Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<UInt16, any Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}
