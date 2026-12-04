public struct Volume: Sendable, Hashable {
    public let value: Int

    public init(clamping raw: Int) {
        value = min(max(raw, 0), 100)
    }

    public static func parse(_ text: String) throws -> (volume: Volume, requested: Int) {
        guard let raw = Int(text) else { throw VolumeError.notAnInteger(text) }
        return (Volume(clamping: raw), raw)
    }
}

public enum VolumeError: Error, Equatable {
    case notAnInteger(String)
    case noCoordinator(groupID: String)
}
