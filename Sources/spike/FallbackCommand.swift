import Foundation
import Router
import SonosKit
import SpotifyKit
import Synchronization

enum FallbackCommand {
    static let defaultLatencyMs = 2000

    static func run(arguments: [String], api: SpotifyAPI) async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard let room = value(of: "--to", in: arguments) else {
            print(usage)
            return
        }
        guard let route = parseRoute(arguments) else {
            print("--via must be auto, connect or queue")
            exit(1)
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
        let resumeRequested = arguments.contains("--resume")
        let restore: RestorePaused = resumeRequested && snapshot.isPlaying ? .resume : .pause
        if resumeRequested && !snapshot.isPlaying { print("note: --resume ignored, the Mac was paused, handing off paused") }
        let connect = ConnectHandoffRoute(
            provider: KeychainWebTokenProvider(), api: api, speaker: member, fromDeviceID: snapshot.deviceID, restore: restore,
            spclientHost: value(of: "--spclient-host", in: arguments)
        )
        let handoff = QueueHandoff(mac: mac, host: target.host, uuid: target.uuid, account: account, latencyCompensationMs: latencyMs)
        let source = MacHandoff.source(from: snapshot)
        let privateFailed = Mutex(false)
        let router = MacToSonosHandoff(connect: connect, queue: {
            if privateFailed.withLock({ $0 }), let playing = await mac.currentlyPlaying(), playing != snapshot.isPlaying {
                print("note: the failed private attempt left the Mac \(playing ? "playing" : "paused")")
            }
            return try await handoff.run(source: source)
        })
        let first = await router.strategyToTry(for: route)
        print("strategy: \(first == .privateConnect ? "connect (private, restore_paused \(restore.rawValue))" : "queue")\(route == .auto && first == .sonosQueue ? " (no web token configured)" : "")")
        if first == .privateConnect {
            print(WebTokenCommand.notice)
            await warnIfSonosQueueMode(host: member.host)
        }
        if dryRun {
            print("dry run, nothing sent")
            return
        }

        let outcome: MacToSonosResult<HandoffReport>
        do {
            outcome = try await router.run(route: route) { reason in
                privateFailed.withLock { $0 = true }
                print("private route failed: \(reason)")
                print("falling back to the Sonos queue")
            }
        } catch {
            print("handoff stopped: \(error)")
            if let result = connect.lastResult {
                printConnectDiagnostics(result)
                printGuard(result)
            }
            print("private hosts contacted: \(connect.contactedHosts.isEmpty ? "none" : connect.contactedHosts.joined(separator: ", "))")
            exit(1)
        }
        print("used: \(outcome.strategy == .privateConnect ? "connect" : "queue")")
        for attempt in outcome.attempts {
            print("  \(attempt.strategy == .privateConnect ? "connect" : "queue") attempt \(attempt.duration.formatted)\(attempt.failure.map { " failed: \($0)" } ?? "")")
        }
        if let result = connect.lastResult {
            printConnectDiagnostics(result)
            printGuard(result)
        }
        guard let report = outcome.queueResult else {
            print("total \(outcome.total.formatted)")
            print("private hosts contacted: \(connect.contactedHosts.joined(separator: ", "))")
            if let verified = connect.lastResult?.verifiedAfter {
                print("verified: \(target.roomName) active after \(Int(verified / .milliseconds(1))) ms")
            }
            print("Spotify now controls the speaker, confirm playback state in the Spotify app")
            return
        }
        for (step, duration) in report.timings {
            print("  \(step.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0)) \(duration.formatted)")
        }
        print("total \(outcome.total.formatted)")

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

    static let usage = """
        usage: spike fallback --to <room> [--via auto|connect|queue] [--resume] [--dry-run] [--cleanup] [--latency-ms <n, default \(defaultLatencyMs)>] [--spclient-host <host>]
          --via auto     private Connect transfer when a web token is configured, else (or on any failure) the Sonos queue (default)
          --via connect  private Connect transfer only, no fallback
          --via queue    Sonos queue only
          --resume       with connect, keep playing on the speaker when the Mac was playing (default: paused)
          --spclient-host <host>  force the Spotify private host instead of the apresolve order, for diagnosis
        The connect route uses an unofficial Spotify endpoint with a user-pasted web token. It is unsupported, against Spotify's developer terms, and may break without notice.
        """

    private static func parseRoute(_ arguments: [String]) -> HandoffRoute? {
        guard let text = value(of: "--via", in: arguments) else { return .auto }
        return switch text {
        case "auto": .auto
        case "connect": .connect
        case "queue": .queue
        default: nil
        }
    }

    private static func warnIfSonosQueueMode(host: String) async {
        guard let media = try? await SOAPClient().call(host: host, service: .avTransport, action: "GetMediaInfo", arguments: [("InstanceID", "0")]),
              let uri = media["CurrentURI"],
              uri.hasPrefix("x-rincon-queue:") || uri.hasPrefix("x-sonos-spotify:")
        else { return }
        print("warning: the speaker is playing from the Sonos queue, Spotify may not see it as a Connect device")
    }

    private static func printConnectDiagnostics(_ result: ConnectHandoffRoute.Result) {
        guard let post = result.post else { return }
        let verify = result.verifyDuration.map { ", verify \($0.formatted)" } ?? ""
        print("connect POST: host=\(post.host) status=\(post.status.map(String.init) ?? "none") in \(post.duration.formatted)\(verify)")
    }

    private static func printGuard(_ result: ConnectHandoffRoute.Result) {
        for action in result.guardActions {
            switch action {
            case .restoredVolume(let from, let to): print("volume guard: restored volume \(from) -> \(to)")
            case .restoredMute: print("volume guard: unmuted")
            case .failed(let reason): print("volume guard: failed: \(reason)")
            }
        }
        if result.guardActions.isEmpty && result.guardSkipped == nil { print("volume guard: nothing to restore") }
        if let skipped = result.guardSkipped { print("volume guard: \(skipped)") }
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
