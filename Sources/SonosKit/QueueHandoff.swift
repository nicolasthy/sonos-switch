import Foundation

public enum HandoffContext: Sendable, Equatable {
    case playlist(id: String)
    case album(id: String)
    case tracks(upcoming: [String])
}

public struct HandoffSource: Sendable {
    public let trackID: String
    public let context: HandoffContext
    public let isPlaying: Bool
    public let position: @Sendable (Date) -> Int

    public init(trackID: String, context: HandoffContext, isPlaying: Bool, position: @escaping @Sendable (Date) -> Int) {
        self.trackID = trackID
        self.context = context
        self.isPlaying = isPlaying
        self.position = position
    }
}

public struct BenignPauseFailure: Error, Sendable {
    public init() {}
}

public protocol HandoffMac: Sendable {
    func readSource() async throws -> HandoffSource
    func pause() async throws
}

public enum HandoffStep: String, Sendable, CaseIterable {
    case readSnapshot, pauseMac, enqueue, setTransport, seekTrack, seekTime, play
}

public struct HandoffPlan: Sendable, Equatable {
    public let stages: [[HandoffStep]]

    public static let standard = HandoffPlan(stages: [
        [.readSnapshot],
        [.pauseMac, .enqueue],
        [.setTransport],
        [.seekTrack],
        [.seekTime],
        [.play],
    ])
}

public struct HandoffFailure: Error, Equatable, Sendable, CustomStringConvertible {
    public let step: HandoffStep
    public let reason: String

    public var description: String { "\(step.rawValue) failed: \(reason)" }
}

public struct HandoffReport: Sendable {
    public let timings: [(step: HandoffStep, duration: Duration)]
    public let total: Duration
    public let queueLengthBefore: Int
    public let addedCount: Int
    public let trackNumber: Int
    public let seekedToMs: Int
    public let seekedAt: Date
    public let played: Bool
    public let context: HandoffContext
    public let expectedPositionMs: @Sendable (Date) -> Int
    public let trackID: String
}

public struct HandoffObservation: Sendable, Equatable {
    public let timeToPlaying: Duration?
    public let relTimeMs: Int
    public let trackID: String?
    public let queueLength: Int
    public let nextTrackID: String?
}

public actor QueueHandoff {
    public static let queuePageSize = 100
    public static let maxURIsPerCall = 16
    public static let playPollInterval = Duration.milliseconds(100)
    public static let playPollLimit = Duration.seconds(4)

    private let soap: SOAPClient
    private let mac: any HandoffMac
    private let host: String
    private let uuid: String
    private let account: SonosSpotifyAccount
    private let latencyCompensationMs: Int
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        soap: SOAPClient = SOAPClient(),
        mac: any HandoffMac,
        host: String,
        uuid: String,
        account: SonosSpotifyAccount,
        latencyCompensationMs: Int = 0,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.soap = soap
        self.mac = mac
        self.host = host
        self.uuid = uuid
        self.account = account
        self.latencyCompensationMs = latencyCompensationMs
        self.now = now
        self.sleep = sleep
    }

    public func run(_ plan: HandoffPlan = .standard, source preRead: HandoffSource? = nil) async throws(HandoffFailure) -> HandoffReport {
        let clock = ContinuousClock()
        let start = clock.now
        var timings: [(step: HandoffStep, duration: Duration)] = []
        var source = preRead
        var enqueued: Enqueued?
        var trackNumber = 0
        var seekedToMs = 0
        var seekedAt = now()
        var played = false

        for stage in plan.stages {
            let results = try await runStage(stage, source: source, enqueued: enqueued, trackNumber: trackNumber, clock: clock)
            timings += results.timings
            source = results.source ?? source
            enqueued = results.enqueued ?? enqueued
            trackNumber = results.trackNumber ?? trackNumber
            if let seek = results.seek { (seekedToMs, seekedAt) = seek }
            played = results.played || played
        }
        guard let source, let enqueued else { throw HandoffFailure(step: .readSnapshot, reason: "plan did not read the snapshot and enqueue") }
        return HandoffReport(
            timings: timings,
            total: clock.now - start,
            queueLengthBefore: enqueued.lengthBefore,
            addedCount: enqueued.added,
            trackNumber: trackNumber,
            seekedToMs: seekedToMs,
            seekedAt: seekedAt,
            played: played,
            context: source.context,
            expectedPositionMs: source.position,
            trackID: source.trackID
        )
    }

    public func observe(_ report: HandoffReport) async throws -> HandoffObservation {
        let clock = ContinuousClock()
        let start = clock.now
        var timeToPlaying: Duration?
        if report.played {
            while clock.now - start < Self.playPollLimit {
                let info = try await soap.call(host: host, service: .avTransport, action: "GetTransportInfo", arguments: [("InstanceID", "0")])
                if info["CurrentTransportState"] == "PLAYING" {
                    timeToPlaying = clock.now - start
                    break
                }
                try await sleep(Self.playPollInterval)
            }
        }
        let position = try await soap.call(host: host, service: .avTransport, action: "GetPositionInfo", arguments: [("InstanceID", "0")])
        let queue = try await queueItems(from: max(report.trackNumber - 1, 0), count: 2)
        let current = position["Track"].flatMap { Int($0) } ?? report.trackNumber
        return HandoffObservation(
            timeToPlaying: timeToPlaying,
            relTimeMs: Self.parseRelTime(position["RelTime"]),
            trackID: queue.items.first { $0.position == current }?.spotifyTrackID,
            queueLength: queue.total,
            nextTrackID: queue.items.first { $0.position == current + 1 }?.spotifyTrackID
        )
    }

    public func removeAdded(_ report: HandoffReport) async throws {
        guard report.addedCount > 0 else { return }
        _ = try? await soap.call(host: host, service: .avTransport, action: "Pause", arguments: [("InstanceID", "0")])
        try await soap.call(
            host: host, service: .avTransport, action: "RemoveTrackRangeFromQueue",
            arguments: [
                ("InstanceID", "0"),
                ("StartingIndex", "\(report.queueLengthBefore + 1)"),
                ("NumberOfTracks", "\(report.addedCount)"),
                ("UpdateID", "0"),
            ]
        )
    }

    struct Enqueued: Sendable {
        let lengthBefore: Int
        let added: Int
        let firstAddedPosition: Int
    }

    private struct StageResult {
        var timings: [(step: HandoffStep, duration: Duration)] = []
        var source: HandoffSource?
        var enqueued: Enqueued?
        var trackNumber: Int?
        var seek: (Int, Date)?
        var played = false
    }

    private func runStage(
        _ stage: [HandoffStep],
        source: HandoffSource?,
        enqueued: Enqueued?,
        trackNumber: Int,
        clock: ContinuousClock
    ) async throws(HandoffFailure) -> StageResult {
        var result = StageResult()
        let parallelPause = stage.contains(.pauseMac) && stage.contains(.enqueue)
        let pauseTask: Task<Duration, any Error>? = parallelPause
            ? Task { try await Self.timed(clock) { try await self.pauseMac() } }
            : nil

        do {
            for step in stage {
                let begin = clock.now
                switch step {
                case .readSnapshot:
                    if source == nil { result.source = try await guarded(.readSnapshot) { try await self.mac.readSource() } }
                case .pauseMac:
                    if pauseTask == nil { try await guarded(.pauseMac) { try await self.pauseMac() } } else { continue }
                case .enqueue:
                    guard let source else { throw HandoffFailure(step: .enqueue, reason: "no snapshot") }
                    let added = try await guarded(.enqueue) { try await self.enqueue(source) }
                    result.enqueued = added
                    result.trackNumber = try await guarded(.enqueue) { try await self.locate(source, in: added) }
                case .setTransport:
                    try await guarded(.setTransport) {
                        try await self.soap.call(
                            host: self.host, service: .avTransport, action: "SetAVTransportURI",
                            arguments: [("InstanceID", "0"), ("CurrentURI", "x-rincon-queue:\(self.uuid)#0"), ("CurrentURIMetaData", "")]
                        )
                    }
                case .seekTrack:
                    try await guarded(.seekTrack) {
                        try await self.soap.call(
                            host: self.host, service: .avTransport, action: "Seek",
                            arguments: [("InstanceID", "0"), ("Unit", "TRACK_NR"), ("Target", "\(trackNumber)")]
                        )
                    }
                case .seekTime:
                    guard let source else { throw HandoffFailure(step: .seekTime, reason: "no snapshot") }
                    let at = now()
                    let target = source.position(at) + (source.isPlaying ? latencyCompensationMs : 0)
                    try await guarded(.seekTime) {
                        try await self.soap.call(
                            host: self.host, service: .avTransport, action: "Seek",
                            arguments: [("InstanceID", "0"), ("Unit", "REL_TIME"), ("Target", Self.relTime(target))]
                        )
                    }
                    result.seek = (target, at)
                case .play:
                    if source?.isPlaying == true {
                        try await guarded(.play) {
                            try await self.soap.call(
                                host: self.host, service: .avTransport, action: "Play",
                                arguments: [("InstanceID", "0"), ("Speed", "1")]
                            )
                        }
                        result.played = true
                    }
                }
                result.timings.append((step, clock.now - begin))
            }
            if let pauseTask {
                do {
                    result.timings.append((.pauseMac, try await pauseTask.value))
                } catch {
                    throw HandoffFailure(step: .pauseMac, reason: Self.describe(error))
                }
            }
        } catch let failure as HandoffFailure {
            pauseTask?.cancel()
            throw failure
        } catch {
            pauseTask?.cancel()
            throw HandoffFailure(step: stage[0], reason: Self.describe(error))
        }
        return result
    }

    @discardableResult
    private func guarded<T: Sendable>(_ step: HandoffStep, _ body: () async throws -> T) async throws(HandoffFailure) -> T {
        do {
            return try await body()
        } catch let failure as HandoffFailure {
            throw failure
        } catch {
            throw HandoffFailure(step: step, reason: Self.describe(error))
        }
    }

    private func pauseMac() async throws {
        do { try await mac.pause() } catch is BenignPauseFailure {}
    }

    private static func timed(_ clock: ContinuousClock, _ body: @Sendable () async throws -> Void) async throws -> Duration {
        let start = clock.now
        try await body()
        return clock.now - start
    }

    private func enqueue(_ source: HandoffSource) async throws -> Enqueued {
        let before = try await queueItems(from: 0, count: 1).total
        let added: Int
        switch source.context {
        case .playlist(let id):
            added = try await addOne(
                uri: SonosSpotifyURI.container(.playlist, id: id, account: account),
                metadata: SpotifyDIDL.container(.playlist, id: id, account: account)
            )
        case .album(let id):
            added = try await addOne(
                uri: SonosSpotifyURI.container(.album, id: id, account: account),
                metadata: SpotifyDIDL.container(.album, id: id, account: account)
            )
        case .tracks(let upcoming):
            added = try await addTracks([source.trackID] + upcoming)
        }
        return Enqueued(lengthBefore: before, added: added, firstAddedPosition: before + 1)
    }

    private func addOne(uri: String, metadata: String) async throws -> Int {
        let response = try await soap.call(
            host: host, service: .avTransport, action: "AddURIToQueue",
            arguments: [
                ("InstanceID", "0"), ("EnqueuedURI", uri), ("EnqueuedURIMetaData", metadata),
                ("DesiredFirstTrackNumberEnqueued", "0"), ("EnqueueAsNext", "0"),
            ]
        )
        return response["NumTracksAdded"].flatMap { Int($0) } ?? 0
    }

    private func addTracks(_ ids: [String]) async throws -> Int {
        var added = 0
        for start in stride(from: 0, to: ids.count, by: Self.maxURIsPerCall) {
            let chunk = Array(ids[start..<min(start + Self.maxURIsPerCall, ids.count)])
            let response = try await soap.call(
                host: host, service: .avTransport, action: "AddMultipleURIsToQueue",
                arguments: [
                    ("InstanceID", "0"), ("UpdateID", "0"), ("NumberOfURIs", "\(chunk.count)"),
                    ("EnqueuedURIs", chunk.map { SonosSpotifyURI.track(id: $0, account: account) }.joined(separator: " ")),
                    ("EnqueuedURIsMetaData", chunk.map { SpotifyDIDL.track(id: $0, account: account) }.joined(separator: " ")),
                    ("ContainerURI", ""), ("ContainerMetaData", ""),
                    ("DesiredFirstTrackNumberEnqueued", "0"), ("EnqueueAsNext", "0"),
                ]
            )
            added += response["NumTracksAdded"].flatMap { Int($0) } ?? 0
        }
        return added
    }

    private func locate(_ source: HandoffSource, in enqueued: Enqueued) async throws -> Int {
        switch source.context {
        case .tracks:
            return enqueued.firstAddedPosition
        case .playlist, .album:
            var start = enqueued.lengthBefore
            let end = enqueued.lengthBefore + enqueued.added
            while start < end {
                let page = try await queueItems(from: start, count: Self.queuePageSize)
                if let hit = page.items.first(where: { $0.spotifyTrackID == source.trackID }) { return hit.position }
                start += Self.queuePageSize
            }
            throw HandoffFailure(step: .enqueue, reason: "track \(source.trackID) not found in the expanded queue")
        }
    }

    private func queueItems(from start: Int, count: Int) async throws -> (total: Int, items: [SonosQueueItem]) {
        let response = try await soap.call(
            host: host, service: .contentDirectory, action: "Browse",
            arguments: [
                ("ObjectID", "Q:0"), ("BrowseFlag", "BrowseDirectChildren"), ("Filter", "*"),
                ("StartingIndex", "\(start)"), ("RequestedCount", "\(count)"), ("SortCriteria", ""),
            ]
        )
        let total = response["TotalMatches"].flatMap { Int($0) } ?? 0
        return (total, SonosQueueParser.items(response["Result"] ?? "", firstPosition: start + 1))
    }

    public static func relTime(_ milliseconds: Int) -> String {
        let totalSeconds = max(0, milliseconds) / 1000
        return String(format: "%d:%02d:%02d", totalSeconds / 3600, totalSeconds % 3600 / 60, totalSeconds % 60)
    }

    static func parseRelTime(_ text: String?) -> Int {
        guard let parts = text?.split(separator: ":").compactMap({ Int($0) }), parts.count == 3 else { return 0 }
        return (parts[0] * 3600 + parts[1] * 60 + parts[2]) * 1000
    }

    static func describe(_ error: any Error) -> String {
        guard let soapError = error as? SOAPError else { return "\(error)" }
        switch soapError {
        case .fault(let code, let description):
            let meaning = switch code {
            case "800": "Sonos rejected the item (wrong sid or service type, or Spotify not linked on the speaker)"
            case "714": "Sonos rejected the item metadata or URI (illegal MIME type)"
            case "701": "no content in the queue, or invalid transition"
            case "402": "invalid arguments"
            default: description ?? "UPnP error"
            }
            return "UPnP \(code): \(meaning)"
        case .httpStatus(let status): return "speaker answered HTTP \(status)"
        case .malformedResponse: return "malformed speaker response"
        }
    }
}
