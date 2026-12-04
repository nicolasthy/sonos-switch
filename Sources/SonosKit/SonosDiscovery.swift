public struct SonosDiscovery: Sendable {
    private let sources: [any HostSource]
    private let describer: any SpeakerDescriber

    public init(
        sources: [any HostSource] = [BonjourHostSource(), SSDPHostSource()],
        describer: any SpeakerDescriber = HTTPSpeakerDescriber()
    ) {
        self.sources = sources
        self.describer = describer
    }

    public func speakers() -> AsyncStream<SonosSpeaker> {
        AsyncStream { continuation in
            let task = Task {
                let seen = SeenSet()
                await withTaskGroup(of: Void.self) { group in
                    for source in sources {
                        group.addTask {
                            await withTaskGroup(of: Void.self) { describes in
                                for await host in source.hosts() {
                                    guard await seen.insert(host: host) else { continue }
                                    describes.addTask {
                                        guard let speaker = try? await describer.describe(host: host),
                                              await seen.insert(uuid: speaker.uuid)
                                        else { return }
                                        continuation.yield(speaker)
                                    }
                                }
                            }
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private actor SeenSet {
        private var hosts = Set<String>()
        private var uuids = Set<String>()

        func insert(host: String) -> Bool { hosts.insert(host).inserted }
        func insert(uuid: String) -> Bool { uuids.insert(uuid).inserted }
    }
}
