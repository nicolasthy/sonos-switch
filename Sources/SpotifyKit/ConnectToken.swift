public enum ConnectTokenError: Error, Equatable, Sendable, CustomStringConvertible {
    case badLength(Int)
    case invalidCharacters

    public var description: String {
        switch self {
        case .badLength(let count):
            "token has \(count) characters, expected \(ConnectToken.lengthRange.lowerBound)-\(ConnectToken.lengthRange.upperBound), paste the whole value after 'Bearer '"
        case .invalidCharacters:
            "token contains characters outside A-Z a-z 0-9 _ . -, paste only the value of the authorization header"
        }
    }
}

public struct ConnectToken: Sendable, Equatable {
    public static let lengthRange = 100...1000
    private static let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-")
    private static let bearerPrefix = "bearer"

    let rawValue: String

    public init(pasted: String) throws(ConnectTokenError) {
        let trimmed = pasted.drop { $0.isWhitespace }
        let text = (Self.droppingBearer(trimmed) ?? trimmed).filter { !$0.isWhitespace }
        guard Self.lengthRange.contains(text.count) else { throw .badLength(text.count) }
        guard text.allSatisfy(Self.allowed.contains) else { throw .invalidCharacters }
        rawValue = text
    }

    private static func droppingBearer(_ text: Substring) -> Substring? {
        guard text.lowercased().hasPrefix(bearerPrefix) else { return nil }
        let rest = text.dropFirst(bearerPrefix.count)
        return rest.first?.isWhitespace == true || rest.isEmpty ? rest : nil
    }

    public var characterCount: Int { rawValue.count }

    public var authorizationHeader: String { "Bearer \(rawValue)" }
}

extension ConnectToken: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "Bearer <redacted>" }
    public var debugDescription: String { description }
}

extension ConnectToken: CustomReflectable {
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
