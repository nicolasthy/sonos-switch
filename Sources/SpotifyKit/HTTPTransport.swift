import Foundation

public typealias HTTPTransport = @Sendable (URLRequest) async throws -> (Data, Int)

public func urlSessionTransport(session: URLSession = .shared) -> HTTPTransport {
    { request in
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
