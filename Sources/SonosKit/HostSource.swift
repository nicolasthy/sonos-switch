public protocol HostSource: Sendable {
    func hosts() -> AsyncStream<String>
}
