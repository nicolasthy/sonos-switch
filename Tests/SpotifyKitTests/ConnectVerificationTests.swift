import Foundation
import Synchronization
import Testing
@testable import SpotifyKit

private struct PlayerDown: Error {}

private final class FakeWorld: Sendable {
    private struct State {
        var elapsed = Duration.zero
        var polls = 0
        var sleeps = 0
        var transfers = 0
    }

    private let base = ContinuousClock.now
    private let state = Mutex(State())
    private let script: @Sendable (Int) throws -> PlayerState?

    init(_ script: @escaping @Sendable (Int) throws -> PlayerState?) { self.script = script }

    var polls: Int { state.withLock { $0.polls } }
    var transfers: Int { state.withLock { $0.transfers } }

    func verification(target: String = "Bureau") -> ConnectVerification {
        ConnectVerification(
            target: target,
            readPlayer: { [self] in
                let poll = state.withLock { state -> Int in
                    state.polls += 1
                    return state.polls
                }
                return try script(poll)
            },
            clock: { [self] in base.advanced(by: state.withLock { $0.elapsed }) },
            sleep: { [self] duration in state.withLock { $0.elapsed += duration } }
        )
    }

    func transfer(_ outcome: ConnectTransferOutcome) -> @Sendable () async throws -> ConnectTransferOutcome {
        { [self] in
            state.withLock { $0.transfers += 1 }
            return outcome
        }
    }
}

private func player(_ name: String, playing: Bool = true) -> PlayerState {
    PlayerState(device: PlayerDevice(id: nil, name: name, type: "Speaker"), isPlaying: playing, progressMs: 0, item: nil, contextURI: nil, shuffle: false, repeatState: "off")
}

private let mac = player("Nicolas's MacBook")

@Suite struct VerifiedConnectTransferTests {
    @Test func successOnceThePlayerFlipsToTheTarget() async throws {
        let world = FakeWorld { poll in poll >= 3 ? player("Bureau") : mac }
        let result = try await VerifiedConnectTransfer(transfer: world.transfer(.success(ackID: "1")), verification: world.verification()).run()
        #expect(result.outcome == .success(ackID: "1"))
        #expect(result.verifiedAfter == .milliseconds(500))
        #expect(result.speakerTookOver)
        #expect(world.polls == 3)
    }

    @Test func notEffectiveWhenThePlayerNeverChanges() async throws {
        let world = FakeWorld { _ in mac }
        let result = try await VerifiedConnectTransfer(transfer: world.transfer(.success(ackID: nil)), verification: world.verification()).run()
        guard case .notEffective = result.outcome else { Issue.record("expected notEffective, got \(result.outcome)"); return }
        #expect(!result.speakerTookOver)
        #expect(result.verifyDuration == .seconds(4))
        #expect(world.polls == 17)
    }

    @Test func macStillActiveAndPlayingIsNeverSuccess() async throws {
        let world = FakeWorld { _ in player("Nicolas's MacBook", playing: true) }
        #expect(try await world.verification().run() == .notEffective)
    }

    @Test func nilPlayerMeansNotYet() async throws {
        let world = FakeWorld { poll in poll < 3 ? nil : player("Bureau") }
        #expect(try await world.verification().run() == .effective(after: .milliseconds(500)))
    }

    @Test func otherNonMacDeviceIsNotEffective() async throws {
        let world = FakeWorld { _ in player("Séjour") }
        #expect(try await world.verification().run() == .notEffective)
    }

    @Test func otherDeviceWithMatchingNameIsEffective() async throws {
        let world = FakeWorld { _ in player("bureau (Sonos)") }
        #expect(try await world.verification().run() == .effective(after: .zero))
    }

    @Test(arguments: [
        ConnectTransferOutcome.unauthorized, .forbidden, .notFound, .serverError(status: 503), .rateLimited(retryAfter: nil), .rejected(status: 400), .networkError("down"),
    ])
    func failuresPassThroughWithoutVerifying(outcome: ConnectTransferOutcome) async throws {
        let world = FakeWorld { _ in player("Bureau") }
        let result = try await VerifiedConnectTransfer(transfer: world.transfer(outcome), verification: world.verification()).run()
        #expect(result.outcome == outcome)
        #expect(result.verifiedAfter == nil)
        #expect(result.verifyDuration == nil)
        #expect(world.polls == 0)
    }

    @Test func pollErrorsAreRetriedUntilTheDeadline() async throws {
        let world = FakeWorld { _ in throw PlayerDown() }
        let result = try await VerifiedConnectTransfer(transfer: world.transfer(.success(ackID: nil)), verification: world.verification()).run()
        guard case .notEffective = result.outcome else { Issue.record("expected notEffective"); return }
        #expect(world.polls == 17)
    }

    @Test func pollErrorsThenTargetIsStillEffective() async throws {
        let world = FakeWorld { poll in
            if poll < 3 { throw PlayerDown() }
            return player("Bureau")
        }
        #expect(try await world.verification().run() == .effective(after: .milliseconds(500)))
    }

    @Test func notEffectiveMessageExplainsAndOffersQueue() {
        let message = ConnectTransferOutcome.notEffective(reason: "x").failureMessage
        #expect(message == "Spotify accepted the request but the speaker never became active. It is probably idle for Spotify: select it once in the Spotify app, or use --via queue")
        #expect(!ConnectTransferOutcome.notEffective(reason: "x").isSuccess)
    }
}

@Suite struct DeviceNameMatchingTests {
    @Test(arguments: [
        ("Bureau", "Bureau", true),
        ("bureau", "Bureau", true),
        ("BUREAU", "bureau", true),
        ("Séjour", "Sejour", true),
        ("sejour", "Séjour", true),
        ("Bureau (Sonos)", "Bureau", true),
        ("Bureau - Sonos", "bureau", true),
        ("Bureau 2", "Bureau", false),
        ("Bureau", "Bureau 2", false),
        ("Bureaux", "Bureau", false),
        ("Nicolas's MacBook", "Bureau", false),
        ("", "Bureau", false),
    ])
    func matches(device: String, room: String, expected: Bool) {
        #expect(DeviceMapper.isSameName(device, as: room) == expected)
    }
}
