import Testing
@testable import SonosKit

private let host = "192.168.1.16"
private let member = ZoneMember(uuid: "RINCON_000E58FDC66601400", roomName: "Bureau", host: host)

private func makeGuard(_ speakers: FakeSpeakers) -> VolumeGuard {
    VolumeGuard(
        controller: VolumeController(soap: speakers.makeClient()),
        member: member,
        sleep: { _ in await Task.yield() }
    )
}

private func room(volume: Int, muted: Bool = false) -> FakeSpeakers {
    var room = FakeSpeakers.Room(volume: volume)
    room.muted = muted
    return FakeSpeakers(rooms: [host: room])
}

private func spotifyTakesOver(_ speakers: FakeSpeakers) -> @Sendable () async throws -> Bool {
    {
        await Task.yield()
        speakers.update(host: host) { $0.volume = 0; $0.muted = true }
        await Task.yield()
        return true
    }
}

@Suite struct VolumeGuardTests {
    @Test func restoresVolumeAndMuteAfterTakeover() async throws {
        let speakers = room(volume: 13)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()
        #expect(saved == RoomAudio(volume: 13, muted: false))

        let result = try await guardian.protect(saved: saved, during: spotifyTakesOver(speakers), settleAfter: { $0 })

        #expect(result.actions == [.restoredVolume(from: 0, to: 13), .restoredMute])
        #expect(try await guardian.capture() == saved)
        let writes = speakers.requests.filter { $0.hasSuffix("SetVolume") || $0.hasSuffix("SetMute") }
        #expect(writes == ["\(host) SetVolume", "\(host) SetMute"])
    }

    @Test func skipsRestoreWhenUserChangedVolumeAndMute() async throws {
        let speakers = room(volume: 13)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()

        let result = try await guardian.protect(
            saved: saved,
            during: {
                speakers.update(host: host) { $0.volume = 22; $0.muted = false }
                await Task.yield()
                return true
            },
            settleAfter: { $0 }
        )

        #expect(result.actions.isEmpty)
        #expect(try await guardian.capture() == RoomAudio(volume: 22, muted: false))
        #expect(!speakers.requests.contains { $0.hasSuffix("SetVolume") || $0.hasSuffix("SetMute") })
    }

    @Test func keepsMuteWhenItWasMutedBefore() async throws {
        let speakers = room(volume: 9, muted: true)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()
        let result = try await guardian.protect(saved: saved, during: spotifyTakesOver(speakers), settleAfter: { $0 })

        #expect(result.actions == [.restoredVolume(from: 0, to: 9)])
        #expect(try await guardian.capture() == RoomAudio(volume: 9, muted: true))
        #expect(!speakers.requests.contains { $0.hasSuffix("SetMute") })
    }

    @Test func leavesZeroVolumeAloneWhenItWasZero() async throws {
        let speakers = room(volume: 0)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()
        let result = try await guardian.protect(saved: saved, during: spotifyTakesOver(speakers), settleAfter: { $0 })

        #expect(result.actions == [.restoredMute])
        #expect(!speakers.requests.contains { $0.hasSuffix("SetVolume") })
    }

    @Test func restoresWhileTheTransferIsStillRunning() async throws {
        let speakers = room(volume: 13)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()
        let observed = Observed()

        _ = try await guardian.protect(
            saved: saved,
            during: {
                speakers.update(host: host) { $0.volume = 0; $0.muted = true }
                for _ in 0..<200 {
                    await Task.yield()
                    if (try? await guardian.capture()) == saved { await observed.set(true); break }
                }
                return true
            },
            settleAfter: { $0 }
        )

        #expect(await observed.value)
    }

    @Test func failedOperationStopsGuardAndRethrows() async throws {
        struct Boom: Error {}
        let speakers = room(volume: 13)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()

        await #expect(throws: Boom.self) {
            try await guardian.protect(saved: saved, during: { () async throws -> Bool in throw Boom() }, settleAfter: { $0 })
        }
        #expect(!speakers.requests.contains { $0.hasSuffix("SetVolume") || $0.hasSuffix("SetMute") })
    }

    @Test func unsuccessfulOutcomeDoesNotWaitToSettle() async throws {
        let speakers = room(volume: 13)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()
        let before = speakers.requests.count

        let result = try await guardian.protect(saved: saved, during: { false }, settleAfter: { $0 })

        #expect(result.actions.isEmpty)
        #expect(speakers.requests.count - before < 10)
    }

    @Test func ineffectiveTransferLeavesVolumeUntouched() async throws {
        let speakers = room(volume: 13)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()

        let result = try await guardian.protect(saved: saved, during: { false }, settleAfter: { $0 })

        #expect(result.actions.isEmpty)
        #expect(try await guardian.capture() == saved)
        #expect(!speakers.requests.contains { $0.hasSuffix("SetVolume") || $0.hasSuffix("SetMute") })
    }

    @Test func unreadableSpeakerReportsFailureOnce() async throws {
        let speakers = room(volume: 13)
        let guardian = makeGuard(speakers)
        let saved = try await guardian.capture()
        speakers.update(host: host) { $0.failing = true }

        let result = try await guardian.protect(saved: saved, during: { true }, settleAfter: { $0 })

        #expect(result.actions.count == 1)
        guard case .failed = result.actions[0] else { Issue.record("expected failed"); return }
    }
}

private actor Observed {
    private(set) var value = false
    func set(_ newValue: Bool) { value = newValue }
}
