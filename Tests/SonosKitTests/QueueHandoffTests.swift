import Foundation
import Synchronization
import Testing
@testable import SonosKit

private let account = SonosSpotifyAccount(sid: 9, serviceType: 2311, serialNumber: nil)

private func queueDIDL(ids: [String], first: Int) -> String {
    let items = ids.enumerated().map { index, id in
        "<item id=\"Q:0/\(first + index)\" parentID=\"Q:0\" restricted=\"true\"><res>x-sonos-spotify:spotify%3atrack%3a\(id)?sid=9&amp;flags=8232&amp;sn=2</res><dc:title>\(id)</dc:title></item>"
    }
    return "<DIDL-Lite xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\">\(items.joined())</DIDL-Lite>"
}

private final class FakeMac: HandoffMac, Sendable {
    let events: EventLog
    let source: HandoffSource
    let failRead: Bool
    let failPause: Bool
    let benignPause: Bool

    init(events: EventLog, source: HandoffSource, failRead: Bool = false, failPause: Bool = false, benignPause: Bool = false) {
        self.events = events
        self.source = source
        self.failRead = failRead
        self.failPause = failPause
        self.benignPause = benignPause
    }

    func readSource() async throws -> HandoffSource {
        events.add("mac.read")
        if failRead { throw SOAPError.malformedResponse }
        return source
    }

    func pause() async throws {
        events.add("mac.pause.start")
        try await Task.sleep(for: .milliseconds(40))
        events.add("mac.pause.end")
        if benignPause { throw BenignPauseFailure() }
        if failPause { throw SOAPError.malformedResponse }
    }
}

private final class EventLog: Sendable {
    private let state = Mutex<[String]>([])
    var all: [String] { state.withLock { $0 } }
    func add(_ event: String) { state.withLock { $0.append(event) } }
    func index(of event: String) -> Int? { all.firstIndex(of: event) }
}

private final class FakeQueueSpeaker: Sendable {
    let events: EventLog
    let existing: Int
    let expanded: [String]
    let failAction: String?
    let faultCode: String
    private let added = Mutex(0)
    private let seekTargets = Mutex<[String]>([])
    var timeSeeks: [String] { seekTargets.withLock { $0 } }

    init(events: EventLog, existing: Int = 0, expanded: [String] = [], failAction: String? = nil, faultCode: String = "800") {
        self.events = events
        self.existing = existing
        self.expanded = expanded
        self.failAction = failAction
        self.faultCode = faultCode
    }

    func client() -> SOAPClient {
        SOAPClient { [self] request in
            let header = request.value(forHTTPHeaderField: "SOAPACTION") ?? ""
            let action = header.split(separator: "#").last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) } ?? ""
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            var label = action
            if action == "Seek" { label += body.contains("TRACK_NR") ? ".track" : ".time" }
            events.add("soap.\(label)")
            if label == "Seek.time", let target = body.firstMatch(of: /<Target>([^<]*)</)?.1 { seekTargets.withLock { $0.append(String(target)) } }
            if failAction == "soap.\(label)" { return (Data(fault().utf8), 500) }
            return (Data(Fixtures.soapResponse(action: action, service: SonosService.avTransport.urn, body: responseBody(action: action, body: body)).utf8), 200)
        }
    }

    private func fault() -> String {
        Fixtures.upnpFault.replacingOccurrences(of: "701", with: faultCode)
    }

    private func responseBody(action: String, body: String) -> String {
        switch action {
        case "Browse":
            let start = Int(body.firstMatch(of: /<StartingIndex>(\d+)</)?.1 ?? "0") ?? 0
            let ids = (0..<existing).map { "OLD\($0)" } + (added.withLock { $0 } > 0 ? expanded : [])
            let total = ids.count
            let count = Int(body.firstMatch(of: /<RequestedCount>(\d+)</)?.1 ?? "100") ?? 100
            let page = Array(ids.dropFirst(start).prefix(count))
            return "<NumberReturned>\(page.count)</NumberReturned><TotalMatches>\(total)</TotalMatches><Result>\(Fixtures.escapeXML(queueDIDL(ids: page, first: start + 1)))</Result>"
        case "AddURIToQueue":
            added.withLock { $0 = expanded.count }
            return "<NumTracksAdded>\(expanded.count)</NumTracksAdded>"
        case "AddMultipleURIsToQueue":
            let count = Int(body.firstMatch(of: /<NumberOfURIs>(\d+)</)?.1 ?? "0") ?? 0
            added.withLock { $0 = count }
            return "<NumTracksAdded>\(count)</NumTracksAdded>"
        default: return ""
        }
    }
}

private func source(context: HandoffContext, playing: Bool = true, track: String = "T3") -> HandoffSource {
    HandoffSource(trackID: track, context: context, isPlaying: playing, position: { _ in 3_725_000 })
}

private struct Rig {
    let events = EventLog()
    func handoff(
        _ source: HandoffSource, speaker: FakeQueueSpeaker, failRead: Bool = false, failPause: Bool = false, benignPause: Bool = false,
        now: @escaping @Sendable () -> Date = { Date() }
    ) -> QueueHandoff {
        QueueHandoff(
            soap: speaker.client(),
            mac: FakeMac(events: events, source: source, failRead: failRead, failPause: failPause, benignPause: benignPause),
            host: "h", uuid: "RINCON_X", account: account, now: now
        )
    }
}

@Suite struct QueueHandoffTests {
    @Test func planRunsPauseAndEnqueueTogetherThenStrictOrder() {
        let stages = HandoffPlan.standard.stages
        #expect(stages.first == [.readSnapshot])
        #expect(Set(stages[1]) == [.pauseMac, .enqueue])
        #expect(stages.dropFirst(2).flatMap { $0 } == [.setTransport, .seekTrack, .seekTime, .play])
        #expect(stages.dropFirst(2).allSatisfy { $0.count == 1 })
    }

    @Test func playlistHandoffFindsTrackIndexAndSeeksInOrder() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, existing: 2, expanded: ["T1", "T2", "T3", "T4"])
        let handoff = rig.handoff(source(context: .playlist(id: "P")), speaker: speaker)
        let report = try await handoff.run()

        #expect(report.trackNumber == 5)
        #expect(report.queueLengthBefore == 2)
        #expect(report.addedCount == 4)
        #expect(report.seekedToMs == 3_725_000)
        let soapEvents = rig.events.all.filter { $0.hasPrefix("soap.") && $0 != "soap.Browse" }
        #expect(soapEvents == ["soap.AddURIToQueue", "soap.SetAVTransportURI", "soap.Seek.track", "soap.Seek.time", "soap.Play"])
        #expect(report.timings.map(\.step).contains(.pauseMac))
    }

    @Test func pauseMacOverlapsEnqueueAndFinishesBeforeTransport() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        _ = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker).run()
        let events = rig.events.all
        let pauseStart = try #require(events.firstIndex(of: "mac.pause.start"))
        let enqueue = try #require(events.firstIndex(of: "soap.AddURIToQueue"))
        let pauseEnd = try #require(events.firstIndex(of: "mac.pause.end"))
        let transport = try #require(events.firstIndex(of: "soap.SetAVTransportURI"))
        #expect(pauseStart < pauseEnd)
        #expect(enqueue < pauseEnd)
        #expect(pauseEnd < transport)
        #expect(try #require(events.firstIndex(of: "mac.read")) < pauseStart)
    }

    @Test func trackListContextEnqueuesCurrentThenUpcomingAndSeeksToFirstAdded() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, existing: 3)
        let report = try await rig.handoff(source(context: .tracks(upcoming: ["N1", "N2"])), speaker: speaker).run()
        #expect(report.trackNumber == 4)
        #expect(report.addedCount == 3)
        #expect(rig.events.all.contains("soap.AddMultipleURIsToQueue"))
        #expect(!rig.events.all.contains("soap.AddURIToQueue"))
    }

    @Test func pausedSourceIsHandedOffWithoutPlay() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        let report = try await rig.handoff(source(context: .album(id: "A"), playing: false), speaker: speaker).run()
        #expect(!report.played)
        #expect(!rig.events.all.contains("soap.Play"))
        #expect(rig.events.all.contains("soap.Seek.time"))
    }

    @Test func trackMissingFromExpandedContainerFailsAtEnqueue() async {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T1", "T2"])
        await #expect(throws: HandoffFailure.self) {
            _ = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker).run()
        }
        #expect(!rig.events.all.contains("soap.SetAVTransportURI"))
    }

    @Test(arguments: [
        ("soap.AddURIToQueue", HandoffStep.enqueue, ["soap.SetAVTransportURI", "soap.Seek.track", "soap.Seek.time", "soap.Play"]),
        ("soap.SetAVTransportURI", .setTransport, ["soap.Seek.track", "soap.Seek.time", "soap.Play"]),
        ("soap.Seek.track", .seekTrack, ["soap.Seek.time", "soap.Play"]),
        ("soap.Seek.time", .seekTime, ["soap.Play"]),
        ("soap.Play", .play, []),
    ])
    func failureAtAStepStopsLaterStepsAndNamesIt(failing: String, step: HandoffStep, later: [String]) async {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"], failAction: failing)
        do {
            _ = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker).run()
            Issue.record("expected failure")
        } catch {
            #expect(error.step == step)
        }
        for event in later { #expect(!rig.events.all.contains(event), "\(event) ran after \(failing) failed") }
    }

    @Test func readFailureStopsEverything() async {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        do {
            _ = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker, failRead: true).run()
            Issue.record("expected failure")
        } catch {
            #expect(error.step == .readSnapshot)
        }
        #expect(rig.events.all == ["mac.read"])
    }

    @Test func pauseFailureStopsBeforeTransport() async {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        do {
            _ = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker, failPause: true).run()
            Issue.record("expected failure")
        } catch {
            #expect(error.step == .pauseMac)
        }
        #expect(!rig.events.all.contains("soap.SetAVTransportURI"))
    }

    @Test(arguments: [
        ("800", "wrong sid or service type"),
        ("714", "metadata or URI"),
        ("701", "invalid transition"),
    ])
    func upnpErrorCodesMapToMeaning(code: String, fragment: String) {
        let text = QueueHandoff.describe(SOAPError.fault(code: code, description: nil))
        #expect(text.hasPrefix("UPnP \(code):"))
        #expect(text.contains(fragment) || (code == "701" && text.contains("no content")))
    }

    @Test func errorMappingReachesTheFailureReason() async {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"], failAction: "soap.AddURIToQueue", faultCode: "800")
        do {
            _ = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker).run()
            Issue.record("expected failure")
        } catch {
            #expect(error.reason.contains("UPnP 800"))
        }
    }

    @Test func suppliedPlayingSnapshotSurvivesMacReportingPausedAfterFailedPrivateAttempt() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        let origin = Date(timeIntervalSince1970: 1_000)
        let upFront = HandoffSource(trackID: "T3", context: .playlist(id: "P"), isPlaying: true, position: { 60_000 + Int($0.timeIntervalSince(origin) * 1000) })
        let pausedNow = source(context: .playlist(id: "P"), playing: false)
        let handoff = rig.handoff(pausedNow, speaker: speaker, now: { origin.addingTimeInterval(5) })
        let report = try await handoff.run(source: upFront)

        #expect(!rig.events.all.contains("mac.read"))
        #expect(report.played)
        #expect(rig.events.all.contains("soap.Play"))
        #expect(speaker.timeSeeks == ["0:01:05"])
    }

    @Test func ownReadAfterMacWasPausedByFailedAttemptSkipsPlay() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        let report = try await rig.handoff(source(context: .playlist(id: "P"), playing: false), speaker: speaker).run()
        #expect(rig.events.all.contains("mac.read"))
        #expect(!report.played)
        #expect(!rig.events.all.contains("soap.Play"))
    }

    @Test func suppliedPausedSnapshotHandsOffPausedWithoutPlayEvenIfMacPlaysNow() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        let upFront = source(context: .playlist(id: "P"), playing: false)
        let report = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker).run(source: upFront)
        #expect(!report.played)
        #expect(!rig.events.all.contains("soap.Play"))
        #expect(!rig.events.all.contains("mac.read"))
        #expect(speaker.timeSeeks == ["1:02:05"])
    }

    @Test func withoutSuppliedSnapshotItReadsItsOwnAndPlays() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        let report = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker).run()
        #expect(rig.events.all.first == "mac.read")
        #expect(report.played)
        #expect(rig.events.all.contains("soap.Play"))
    }

    @Test func benignPauseFailureDoesNotAbortTheHandoff() async throws {
        let rig = Rig()
        let speaker = FakeQueueSpeaker(events: rig.events, expanded: ["T3"])
        let report = try await rig.handoff(source(context: .playlist(id: "P")), speaker: speaker, benignPause: true).run()
        #expect(report.played)
        #expect(rig.events.all.contains("soap.Play"))
        #expect(report.timings.map(\.step).contains(.pauseMac))
    }

    @Test func relTimeFormatsHoursAndParsesBack() {
        #expect(QueueHandoff.relTime(3_725_000) == "1:02:05")
        #expect(QueueHandoff.parseRelTime("1:02:05") == 3_725_000)
        #expect(QueueHandoff.parseRelTime(nil) == 0)
    }
}
