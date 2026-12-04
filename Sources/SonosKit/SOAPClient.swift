import Foundation

public struct SOAPClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private let transport: Transport

    public init(transport: @escaping Transport = SOAPClient.urlSessionTransport()) {
        self.transport = transport
    }

    public static func urlSessionTransport(session: URLSession = SOAPClient.makeSession()) -> Transport {
        { request in
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 5
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }

    public func get(host: String, path: String) async throws -> String {
        let (data, status) = try await transport(URLRequest(url: URL(string: "http://\(host):1400\(path)")!))
        guard (200..<300).contains(status) else { throw SOAPError.httpStatus(status) }
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult
    public func call(
        host: String,
        service: SonosService,
        action: String,
        arguments: [(name: String, value: String)] = []
    ) async throws -> [String: String] {
        var request = URLRequest(url: URL(string: "http://\(host):1400\(service.controlPath)")!)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        request.setValue(SOAPEnvelope.soapAction(service: service, action: action), forHTTPHeaderField: "SOAPACTION")
        request.httpBody = SOAPEnvelope.request(service: service, action: action, arguments: arguments)

        let (data, status) = try await transport(request)
        return try SOAPEnvelope.parseResponse(data, status: status)
    }
}
