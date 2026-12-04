import Foundation
import Network

public struct BonjourHostSource: HostSource {
    private let timeout: Duration

    public init(timeout: Duration = .seconds(3)) {
        self.timeout = timeout
    }

    public func hosts() -> AsyncStream<String> {
        AsyncStream { continuation in
            let queue = DispatchQueue(label: "SonosKit.bonjour")
            let session = Session(queue: queue, continuation: continuation)
            queue.async { session.start() }
            queue.asyncAfter(deadline: .now() + timeout.timeInterval) { session.stop() }
            continuation.onTermination = { _ in queue.async { session.stop() } }
        }
    }

    private final class Session: @unchecked Sendable {
        private let queue: DispatchQueue
        private let continuation: AsyncStream<String>.Continuation
        private var browser: NWBrowser?
        private var connections: [NWEndpoint: NWConnection] = [:]
        private var stopped = false

        init(queue: DispatchQueue, continuation: AsyncStream<String>.Continuation) {
            self.queue = queue
            self.continuation = continuation
        }

        func start() {
            let browser = NWBrowser(for: .bonjour(type: "_sonos._tcp", domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { [self] _, changes in
                for case .added(let result) in changes { resolve(result.endpoint) }
            }
            self.browser = browser
            browser.start(queue: queue)
        }

        func stop() {
            guard !stopped else { return }
            stopped = true
            browser?.cancel()
            connections.values.forEach { $0.cancel() }
            connections.removeAll()
            continuation.finish()
        }

        private func resolve(_ endpoint: NWEndpoint) {
            guard !stopped, connections[endpoint] == nil else { return }
            let parameters = NWParameters.tcp
            if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
                ip.version = .v4
            }
            let connection = NWConnection(to: endpoint, using: parameters)
            connection.stateUpdateHandler = { [self] state in
                guard case .ready = state,
                      case .hostPort(let host, _)? = connection.currentPath?.remoteEndpoint,
                      case .ipv4(let address) = host
                else { return }
                continuation.yield(String(describing: address).components(separatedBy: "%")[0])
                connection.cancel()
            }
            connections[endpoint] = connection
            connection.start(queue: queue)
        }
    }
}

extension Duration {
    var timeInterval: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
