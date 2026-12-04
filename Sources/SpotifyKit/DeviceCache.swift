import Foundation

public actor DeviceCache {
    private let fetch: @Sendable () async throws -> [SpotifyDevice]
    private let clock: @Sendable () -> Date
    private var entry: (devices: [SpotifyDevice], fetchedAt: Date)?

    public init(
        fetch: @escaping @Sendable () async throws -> [SpotifyDevice],
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fetch = fetch
        self.clock = clock
    }

    public func cachedOrFresh(maxAge: TimeInterval) async throws -> [SpotifyDevice] {
        if let entry, clock().timeIntervalSince(entry.fetchedAt) <= maxAge { return entry.devices }
        let devices = try await fetch()
        entry = (devices, clock())
        return devices
    }

    public func invalidate() {
        entry = nil
    }
}
