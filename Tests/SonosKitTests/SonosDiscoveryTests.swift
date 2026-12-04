import Testing
@testable import SonosKit

private struct FakeSource: HostSource {
    let list: [String]
    func hosts() -> AsyncStream<String> {
        AsyncStream { continuation in
            list.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }
}

private struct FakeDescriber: SpeakerDescriber {
    struct Unreachable: Error {}
    let uuidByHost: [String: String]

    func describe(host: String) async throws -> SonosSpeaker {
        guard let uuid = uuidByHost[host] else { throw Unreachable() }
        return SonosSpeaker(roomName: "Room \(host)", uuid: uuid, host: host, modelName: "Fake")
    }
}

@Suite struct SonosDiscoveryTests {
    private func collect(_ discovery: SonosDiscovery) async -> [SonosSpeaker] {
        var result: [SonosSpeaker] = []
        for await speaker in discovery.speakers() { result.append(speaker) }
        return result
    }

    @Test func mergesSourcesAndDeduplicatesByHost() async {
        let discovery = SonosDiscovery(
            sources: [FakeSource(list: ["10.0.0.1", "10.0.0.2"]), FakeSource(list: ["10.0.0.2", "10.0.0.3"])],
            describer: FakeDescriber(uuidByHost: ["10.0.0.1": "A", "10.0.0.2": "B", "10.0.0.3": "C"])
        )
        let speakers = await collect(discovery)
        #expect(Set(speakers.map(\.uuid)) == ["A", "B", "C"])
        #expect(speakers.count == 3)
    }

    @Test func deduplicatesByUuidWhenHostsDiffer() async {
        let discovery = SonosDiscovery(
            sources: [FakeSource(list: ["10.0.0.1", "10.0.0.9"])],
            describer: FakeDescriber(uuidByHost: ["10.0.0.1": "A", "10.0.0.9": "A"])
        )
        #expect(await collect(discovery).count == 1)
    }

    @Test func skipsUnreachableHosts() async {
        let discovery = SonosDiscovery(
            sources: [FakeSource(list: ["10.0.0.1", "10.0.0.7"])],
            describer: FakeDescriber(uuidByHost: ["10.0.0.1": "A"])
        )
        #expect(await collect(discovery).map(\.uuid) == ["A"])
    }
}
