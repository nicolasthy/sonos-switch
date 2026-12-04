import Darwin
import Foundation

public struct SSDPHostSource: HostSource {
    private let timeout: Duration

    public init(timeout: Duration = .seconds(3)) {
        self.timeout = timeout
    }

    public func hosts() -> AsyncStream<String> {
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        return AsyncStream { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                Self.scan(seconds: seconds) { continuation.yield($0) }
                continuation.finish()
            }
        }
    }

    private static func scan(seconds: Double, onHost: (String) -> Void) {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        defer { close(fd) }

        var receiveTimeout = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &receiveTimeout, socklen_t(MemoryLayout<timeval>.size))

        var destination = sockaddr_in()
        destination.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_port = UInt16(1900).bigEndian
        destination.sin_addr.s_addr = inet_addr("239.255.255.250")

        let request = Array(SSDPResponse.searchRequest.utf8)
        let deadline = Date().addingTimeInterval(seconds)
        var nextSend = Date.distantPast
        var seen = Set<String>()
        var buffer = [UInt8](repeating: 0, count: 2048)

        while Date() < deadline {
            if Date() >= nextSend {
                withUnsafePointer(to: &destination) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        _ = sendto(fd, request, request.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
                nextSend = Date().addingTimeInterval(1)
            }
            let count = recv(fd, &buffer, buffer.count, 0)
            guard count > 0,
                  let text = String(bytes: buffer[..<count], encoding: .utf8),
                  let response = SSDPResponse(datagram: text),
                  let host = response.host,
                  seen.insert(host).inserted
            else { continue }
            onHost(host)
        }
    }
}
