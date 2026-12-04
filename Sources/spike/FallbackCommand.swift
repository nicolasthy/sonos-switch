import Foundation
import SonosKit
import SpotifyKit

enum FallbackCommand {
    static let defaultLatencyMs = 2000

    static func run(arguments: [String], api: SpotifyAPI) async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard let room = value(of: "--to", in: arguments) else {
            print("usage: spike fallback --to <room> [--dry-run] [--cleanup] [--latency-ms <n, default \(defaultLatencyMs)>]")
            return
        }
        let dryRun = arguments.contains("--dry-run")
        let cleanup = arguments.contains("--cleanup")
        let latencyMs = value(of: "--latency-ms", in: arguments).flatMap(Int.init) ?? defaultLatencyMs

        guard let host = await TopologyOutput.firstSpeakerHost() else {
            print("no speakers found")
            return
        }
        let groups = try await TopologyClient().zoneGroups(host: host)
        guard let member = TopologyOutput.member(named: room, in: groups.flatMap(\.members)),
              let target = groups.first(where: { $0.members.contains(member) })?.coordinator
        else {
            print("room '\(room)' not found")
            return
        }

        let account = try await SonosSpotifyAccount.read(host: target.host)
        print("account: sid \(account.sid), service type \(account.serviceType), sn \(account.serialNumber.map(String.init) ?? "none (speaker fills it in)")")

        let mac = MacHandoff(api: api, nowProvider: { Date() })
        let snapshot = try await MacHandoff.snapshot(api: api, now: { Date() })
        print("source: \"\(snapshot.trackTitle)\" at \(SpotifyPlaybackSnapshot.relTime(snapshot.positionMs(at: Date()))) \(snapshot.isPlaying ? "playing" : "paused"), context \(describe(snapshot.handoffContext)), \(snapshot.upcomingTrackIDs.count) upcoming tracks from the queue")
        if snapshot.shuffle { print("note: shuffle is on, Sonos queue order will not follow it") }
        print("plan: \(HandoffPlan.standard.stages.map { $0.map(\.rawValue).joined(separator: " + ") }.joined(separator: " -> "))")
        if dryRun {
            print("dry run, nothing sent")
            return
        }

        let handoff = QueueHandoff(mac: mac, host: target.host, uuid: target.uuid, account: account, latencyCompensationMs: latencyMs)
        let report: HandoffReport
        do {
            report = try await handoff.run()
        } catch {
            print("handoff stopped: \(error)")
            exit(1)
        }
        for (step, duration) in report.timings {
            print("  \(step.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0)) \(duration.formatted)")
        }
        print("total \(report.total.formatted)")

        let observation = try await handoff.observe(report)
        let expected = report.expectedPositionMs(Date())
        print("result: \(report.played ? "playing" : "paused") on \(target.roomName), track \(observation.trackID ?? "?") (\(observation.trackID == report.trackID ? "same track" : "DIFFERENT track")), position \(SpotifyPlaybackSnapshot.relTime(observation.relTimeMs)), expected \(SpotifyPlaybackSnapshot.relTime(expected)), drift \(String(format: "%+.1f", Double(observation.relTimeMs - expected) / 1000))s")
        if let timeToPlaying = observation.timeToPlaying { print("audible after Play: \(timeToPlaying.formatted)") }
        print("queue: \(observation.queueLength) tracks (\(report.addedCount) added), next track \(observation.nextTrackID ?? "none") (\(observation.nextTrackID == snapshot.upcomingTrackIDs.first ? "matches" : "differs from") the Mac's next track \(snapshot.upcomingTrackIDs.first ?? "none")), context \(describe(report.context))")
        if case .tracks(let upcoming) = report.context {
            print("context not carried: \(upcoming.count) of at most \(SpotifyHandoffContext.maxUpcomingTracks) upcoming tracks enqueued, shuffle and radio continuation are lost")
        }

        if cleanup {
            try await handoff.removeAdded(report)
            print("cleanup: removed \(report.addedCount) added queue items")
        }
    }

    private static func describe(_ context: SpotifyHandoffContext) -> String {
        switch context {
        case .playlist(let id): "playlist \(id)"
        case .album(let id): "album \(id)"
        case .tracks: "track + upcoming"
        }
    }

    private static func describe(_ context: HandoffContext) -> String {
        switch context {
        case .playlist(let id): "playlist \(id)"
        case .album(let id): "album \(id)"
        case .tracks: "track + upcoming"
        }
    }

    private static func value(of flag: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }
}
