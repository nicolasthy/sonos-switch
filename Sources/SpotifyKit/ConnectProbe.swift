import Foundation
import Network

public struct ConnectEndpoint: Sendable, Equatable {
    public let host: String
    public let port: UInt16
    public let path: String

    public init(host: String, port: UInt16, path: String) {
        self.host = host
        self.port = port
        self.path = path
    }

    public var infoURL: URL? {
        URL(string: "http://\(host):\(port)\(path)?action=getInfo")
    }

    public static func path(fromTXT txt: [String: String]) -> String {
        guard let value = txt.first(where: { $0.key.caseInsensitiveCompare("CPath") == .orderedSame })?.value,
              !value.isEmpty
        else { return "/" }
        return value.hasPrefix("/") ? value : "/" + value
    }
}

public struct ConnectInfo: Sendable, Equatable, Decodable {
    public let deviceID: String
    public let remoteName: String?
    public let hasActiveUser: Bool
    public let libraryVersion: String?
    public let brandDisplayName: String?

    public init(deviceID: String, remoteName: String?, hasActiveUser: Bool, libraryVersion: String?, brandDisplayName: String?) {
        self.deviceID = deviceID
        self.remoteName = remoteName
        self.hasActiveUser = hasActiveUser
        self.libraryVersion = libraryVersion
        self.brandDisplayName = brandDisplayName
    }

    private enum CodingKeys: String, CodingKey {
        case deviceID, remoteName, activeUser, libraryVersion, brandDisplayName
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try container.decode(String.self, forKey: .deviceID)
        remoteName = try container.decodeIfPresent(String.self, forKey: .remoteName)
        hasActiveUser = (try container.decodeIfPresent(String.self, forKey: .activeUser))?.isEmpty == false
        libraryVersion = try container.decodeIfPresent(String.self, forKey: .libraryVersion)
        brandDisplayName = try container.decodeIfPresent(String.self, forKey: .brandDisplayName)
    }

    public static func parse(_ data: Data) throws -> ConnectInfo {
        guard let info = try? JSONDecoder().decode(ConnectInfo.self, from: data) else { throw SpotifyError.malformedResponse }
        return info
    }

    public static func fetch(from endpoint: ConnectEndpoint, transport: HTTPTransport = urlSessionTransport()) async throws -> ConnectInfo {
        guard let url = endpoint.infoURL else { throw SpotifyError.malformedResponse }
        var request = URLRequest(url: url, timeoutInterval: 3)
        request.httpMethod = "GET"
        let (data, status) = try await transport(request)
        guard status == 200 else { throw SpotifyError.apiFailed(status: status) }
        return try parse(data)
    }
}

public enum ConnectEndpointResolver {
    public static func resolve(instance: String, budget: Duration = .seconds(3)) async -> ConnectEndpoint? {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "SpotifyKit.connect-resolver")
            let session = Session(instance: instance, queue: queue, continuation: continuation)
            queue.async { session.start() }
            queue.asyncAfter(deadline: .now() + Double(budget.components.seconds) + Double(budget.components.attoseconds) / 1e18) {
                session.finish(nil)
            }
        }
    }

    private final class Session: @unchecked Sendable {
        private let instance: String
        private let queue: DispatchQueue
        private var continuation: CheckedContinuation<ConnectEndpoint?, Never>?
        private var browser: NWBrowser?
        private var connection: NWConnection?

        init(instance: String, queue: DispatchQueue, continuation: CheckedContinuation<ConnectEndpoint?, Never>) {
            self.instance = instance
            self.queue = queue
            self.continuation = continuation
        }

        func start() {
            let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_spotify-connect._tcp", domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { [self] results, _ in
                guard connection == nil,
                      let result = results.first(where: { Self.name(of: $0.endpoint) == instance })
                else { return }
                var txt: [String: String] = [:]
                if case .bonjour(let record) = result.metadata { txt = record.dictionary }
                connect(to: result.endpoint, path: ConnectEndpoint.path(fromTXT: txt))
            }
            self.browser = browser
            browser.start(queue: queue)
        }

        func finish(_ endpoint: ConnectEndpoint?) {
            guard let pending = continuation else { return }
            continuation = nil
            browser?.cancel()
            connection?.cancel()
            pending.resume(returning: endpoint)
        }

        private func connect(to endpoint: NWEndpoint, path: String) {
            let parameters = NWParameters.tcp
            if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
                ip.version = .v4
            }
            let connection = NWConnection(to: endpoint, using: parameters)
            connection.stateUpdateHandler = { [self] state in
                guard case .ready = state,
                      case .hostPort(let host, let port)? = connection.currentPath?.remoteEndpoint,
                      case .ipv4(let address) = host
                else { return }
                let ip = String(describing: address).components(separatedBy: "%")[0]
                finish(ConnectEndpoint(host: ip, port: port.rawValue, path: path))
            }
            self.connection = connection
            connection.start(queue: queue)
        }

        private static func name(of endpoint: NWEndpoint) -> String? {
            guard case .service(let name, _, _, _) = endpoint else { return nil }
            return name
        }
    }
}
