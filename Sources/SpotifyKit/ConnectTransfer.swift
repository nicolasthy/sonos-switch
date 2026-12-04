import Foundation

public enum RestorePaused: String, Sendable, Equatable {
    case pause, resume
}

public enum ConnectTransferOutcome: Sendable, Equatable {
    case success(ackID: String?)
    case unauthorized
    case notFound
    case forbidden
    case rateLimited(retryAfter: Int?)
    case serverError(status: Int)
    case rejected(status: Int)
    case networkError(String)
    case notEffective(reason: String)

    public static func classify(status: Int, body: Data, retryAfter: Int? = nil) -> ConnectTransferOutcome {
        switch status {
        case 200...299: .success(ackID: ackID(in: body))
        case 401: .unauthorized
        case 403: .forbidden
        case 404: .notFound
        case 429: .rateLimited(retryAfter: retryAfter)
        case 500...599: .serverError(status: status)
        default: .rejected(status: status)
        }
    }

    public var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    public var failureMessage: String? {
        switch self {
        case .success: nil
        case .unauthorized: "HTTP 401, \(WebTokenProviderError.expired)"
        case .notFound: "speaker idle for Spotify (HTTP 404): select it once in the Spotify app, or use --via queue"
        case .forbidden: "Spotify refused the transfer (HTTP 403)"
        case .rateLimited(let seconds): "Spotify rate limit hit (HTTP 429)\(seconds.map { ", retry after \($0)s" } ?? "")"
        case .serverError(let status): "Spotify private endpoint failed (HTTP \(status))"
        case .rejected(let status): "Spotify rejected the transfer request (HTTP \(status))"
        case .networkError(let reason): "could not reach the Spotify private endpoint: \(reason)"
        case .notEffective: "Spotify accepted the request but the speaker never became active. It is probably idle for Spotify: select it once in the Spotify app, or use --via queue"
        }
    }

    private static func ackID(in body: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        switch object["ack_id"] {
        case let text as String: return text
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }
}

public enum ConnectTransferRequest {
    public static func make(host: String, from: String, to: String, restore: RestorePaused, token: ConnectToken) throws -> URLRequest {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let fromPart = from.addingPercentEncoding(withAllowedCharacters: allowed),
              let toPart = to.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "https://\(host)/connect-state/v1/connect/transfer/from/\(fromPart)/to/\(toPart)")
        else { throw SpotifyError.malformedResponse }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue(token.authorizationHeader, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"{"transfer_options":{"restore_paused":"\#(restore.rawValue)"}}"#.utf8)
        return request
    }
}

public enum SpclientHosts {
    public static let resolverURL = URL(string: "https://apresolve.spotify.com/?type=spclient")!

    public static func parse(_ data: Data) -> [String] {
        struct Body: Decodable { let spclient: [String] }
        return (try? JSONDecoder().decode(Body.self, from: data))?.spclient.filter { !$0.isEmpty } ?? []
    }

    public static func resolve() async throws -> [String] {
        let (data, _) = try await URLSession.shared.data(from: resolverURL)
        return parse(data)
    }
}

public actor ConnectTransfer {
    private let tokens: any WebTokenProvider
    private let transport: APITransport
    private let resolveHosts: @Sendable () async throws -> [String]
    private var cachedHosts: [String]?

    public init(
        tokens: any WebTokenProvider,
        transport: @escaping APITransport = urlSessionAPITransport(),
        resolveHosts: @escaping @Sendable () async throws -> [String] = SpclientHosts.resolve
    ) {
        self.tokens = tokens
        self.transport = transport
        self.resolveHosts = resolveHosts
    }

    public func transfer(from: String, to: String, restore: RestorePaused) async throws -> ConnectTransferOutcome {
        let token = try await tokens.token()
        let hosts: [String]
        do {
            hosts = try await candidateHosts()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .networkError(Self.redact("host lookup failed: \(error.localizedDescription)"))
        }
        guard !hosts.isEmpty else { return .networkError("no spclient host available") }

        var lastFailure = ""
        for host in hosts {
            let request = try ConnectTransferRequest.make(host: host, from: from, to: to, restore: restore, token: token)
            do {
                let response = try await transport(request)
                return .classify(status: response.status, body: response.data, retryAfter: response.retryAfterSeconds)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastFailure = Self.redact(error.localizedDescription)
            }
        }
        return .networkError(lastFailure)
    }

    private func candidateHosts() async throws -> [String] {
        if let cachedHosts { return cachedHosts }
        let hosts = try await resolveHosts()
        if !hosts.isEmpty { cachedHosts = hosts }
        return hosts
    }

    public static func redact(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?i)bearer\s+\S+"#, with: "Bearer <redacted>", options: .regularExpression)
    }
}
