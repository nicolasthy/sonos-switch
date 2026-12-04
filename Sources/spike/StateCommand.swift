import Foundation
import SonosKit
import Synchronization

enum StateCommand {
    static func run(arguments: [String]) async {
        let watch = arguments.contains("--watch")
        let interval = value(of: "--interval", in: arguments).flatMap(Double.init) ?? 1.5
        let seconds = value(of: "--seconds", in: arguments).flatMap(Double.init)
        let runs = value(of: "--runs", in: arguments).flatMap(Int.init) ?? 1

        guard let host = await TopologyOutput.firstSpeakerHost() else {
            print("no speakers found")
            return
        }
        let counter = RequestCounter()
        let store = StateStore(soap: counter.makeClient(), topologyHost: host)

        if watch {
            await watchState(store, counter: counter, interval: interval, seconds: seconds)
        } else {
            await snapshot(store, counter: counter, runs: runs)
        }
    }

    private static func snapshot(_ store: StateStore, counter: RequestCounter, runs: Int) async {
        let clock = ContinuousClock()
        for run in 1...max(runs, 1) {
            let before = counter.count
            let start = clock.now
            do {
                let result = try await store.refresh()
                let elapsed = clock.now - start
                if run == 1 { printSnapshot(result) }
                print("refresh \(elapsed.formatted) requests=\(counter.count - before)")
            } catch {
                print("state failed: \(error)")
                return
            }
        }
    }

    private static func printSnapshot(_ result: RefreshResult) {
        let state = result.state
        TopologyOutput.print(state.groups)
        for member in state.groups.flatMap(\.members) {
            guard let room = state.rooms[member.uuid] else { continue }
            print("  \(member.roomName): volume \(room.volume) \(room.muted ? "muted" : "unmuted") \(label(room.transport))")
        }
        for group in state.groups {
            guard let audio = state.groupAudio[group.coordinatorUUID], let coordinator = group.coordinator else { continue }
            print("  group \(coordinator.roomName): volume \(audio.volume) \(audio.muted ? "muted" : "unmuted")")
        }
        for failure in result.failures {
            print("  error \(failure.member.roomName) \(failure.read): \(failure.message)")
        }
    }

    private static func watchState(_ store: StateStore, counter: RequestCounter, interval: Double, seconds: Double?) async {
        let clock = ContinuousClock()
        let start = clock.now
        let printer = Task {
            for await changes in store.watch(interval: .seconds(interval), clock: clock) {
                let stamp = "+\((clock.now - start).formatted)"
                for change in changes {
                    print("\(stamp) \(describe(change))")
                }
                fflush(stdout)
            }
        }

        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        signal(SIGINT, SIG_IGN)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            interrupt.setEventHandler { done.resume() }
            interrupt.resume()
            if let seconds {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { interrupt.cancel(); done.resume() }
            }
        }
        printer.cancel()
        await printer.value
        print("requests: \(counter.count)")
    }

    private static func describe(_ change: StateChange) -> String {
        switch change {
        case .groupsChanged(let groups):
            let rendered = groups.map { group in
                "[" + group.members.map { $0.uuid == group.coordinatorUUID ? "\($0.roomName)*" : $0.roomName }.joined(separator: ", ") + "]"
            }
            return "groups \(rendered.joined(separator: " "))"
        case .roomAppeared(let member, let room):
            return "\(member.roomName) appeared volume \(room.volume) \(room.muted ? "muted" : "unmuted") \(label(room.transport))"
        case .roomDisappeared(let member):
            return "\(member.roomName) disappeared"
        case .roomVolume(let member, let from, let to):
            return "\(member.roomName) volume \(from) -> \(to)"
        case .roomMute(let member, let muted):
            return "\(member.roomName) \(muted ? "muted" : "unmuted")"
        case .transport(let member, let from, let to):
            return "\(member.roomName) transport \(label(from)) -> \(label(to))"
        case .groupVolume(let coordinator, let from, let to):
            return "group \(coordinator.roomName) volume \(from) -> \(to)"
        case .groupMute(let coordinator, let muted):
            return "group \(coordinator.roomName) \(muted ? "muted" : "unmuted")"
        }
    }

    private static func label(_ state: PlaybackState) -> String {
        switch state {
        case .playing: "playing"
        case .paused: "paused"
        case .stopped: "stopped"
        case .transitioning: "transitioning"
        case .other(let raw): raw
        }
    }

    private static func value(of flag: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }
}

private final class RequestCounter: Sendable {
    private let requests = Mutex(0)
    private let session = SOAPClient.makeSession()

    var count: Int { requests.withLock { $0 } }

    func makeClient() -> SOAPClient {
        let transport = SOAPClient.urlSessionTransport(session: session)
        return SOAPClient { [self] request in
            requests.withLock { $0 += 1 }
            return try await transport(request)
        }
    }
}
