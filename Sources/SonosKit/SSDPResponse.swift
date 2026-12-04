import Foundation

public struct SSDPResponse: Sendable, Equatable {
    public let location: URL
    public let usn: String?

    public var host: String? { location.host() }

    public static let searchTarget = "urn:schemas-upnp-org:device:ZonePlayer:1"

    public static let searchRequest = [
        "M-SEARCH * HTTP/1.1",
        "HOST: 239.255.255.250:1900",
        "MAN: \"ssdp:discover\"",
        "MX: 1",
        "ST: \(searchTarget)",
        "", "",
    ].joined(separator: "\r\n")

    public init?(datagram: String) {
        var lines = datagram.components(separatedBy: "\r\n")
        guard let status = lines.first, status.hasPrefix("HTTP/1.1 200") else { return nil }
        lines.removeFirst()

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).uppercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        guard let raw = headers["LOCATION"], let url = URL(string: raw), url.host() != nil else { return nil }
        location = url
        usn = headers["USN"]
    }
}
