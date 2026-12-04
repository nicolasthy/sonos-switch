import Foundation
import Router
import SonosKit
import SpotifyKit
import Synchronization

final class ConnectHandoffRoute: ConnectRoute {
    enum Failure: Error, CustomStringConvertible {
        case noSourceDevice
        case speakerInfo(String)

        var description: String {
            switch self {
            case .noSourceDevice: "Spotify did not report this Mac's device id"
            case .speakerInfo(let reason): "could not read the speaker's Spotify Connect id: \(reason)"
            }
        }
    }

    struct Result: Sendable {
        let guardActions: [VolumeGuardAction]
        let guardSkipped: String?
        let post: PostRecord?
        let verifiedAfter: Duration?
        let verifyDuration: Duration?
    }

    private let provider: KeychainWebTokenProvider
    private let api: SpotifyAPI
    private let speaker: ZoneMember
    private let fromDeviceID: String?
    private let restore: RestorePaused
    private let spclientHost: String?
    private let volumeGuard: VolumeGuard
    private let posts = PostLog()
    private let outcome = Mutex<Result?>(nil)

    init(provider: KeychainWebTokenProvider, api: SpotifyAPI, speaker: ZoneMember, fromDeviceID: String?, restore: RestorePaused, spclientHost: String? = nil) {
        self.provider = provider
        self.api = api
        self.speaker = speaker
        self.fromDeviceID = fromDeviceID
        self.restore = restore
        self.spclientHost = spclientHost
        self.volumeGuard = VolumeGuard(controller: VolumeController(), member: speaker)
    }

    var lastResult: Result? { outcome.withLock { $0 } }

    var contactedHosts: [String] { posts.all.map(\.host) }

    func hasToken() async -> Bool {
        ((try? provider.load()) ?? nil) != nil
    }

    func transfer() async throws -> ConnectTransferOutcome {
        _ = try await provider.token()
        guard let fromDeviceID else { throw Failure.noSourceDevice }
        let toDeviceID = try await speakerDeviceID()

        let log = posts
        let base = urlSessionAPITransport()
        let forcedHost = spclientHost
        let connect = ConnectTransfer(
            tokens: provider,
            transport: { request in
                let clock = ContinuousClock()
                let began = clock.now
                let host = request.url?.host() ?? "?"
                do {
                    let response = try await base(request)
                    log.record(PostRecord(host: host, status: response.status, duration: clock.now - began))
                    return response
                } catch {
                    log.record(PostRecord(host: host, status: nil, duration: clock.now - began))
                    throw error
                }
            },
            resolveHosts: {
                if let forcedHost { return [forcedHost] }
                return try await SpclientHosts.resolve()
            }
        )
        let verification = ConnectVerification(target: speaker.roomName, readPlayer: { [api] in try await api.playerState() })
        let verified = VerifiedConnectTransfer(
            transfer: { [restore] in try await connect.transfer(from: fromDeviceID, to: toDeviceID, restore: restore) },
            verification: verification
        )

        let saved = try? await volumeGuard.capture()
        let run: @Sendable () async throws -> VerifiedConnectTransferResult = { try await verified.run() }
        let result: VerifiedConnectTransferResult
        var actions: [VolumeGuardAction] = []
        if let saved {
            let guarded = try await volumeGuard.protect(saved: saved, during: run, settleAfter: \.speakerTookOver)
            result = guarded.value
            actions = guarded.actions
        } else {
            result = try await run()
        }
        self.outcome.withLock {
            $0 = Result(
                guardActions: actions,
                guardSkipped: saved == nil ? "could not read speaker volume, guard skipped" : nil,
                post: posts.all.last,
                verifiedAfter: result.verifiedAfter,
                verifyDuration: result.verifyDuration
            )
        }
        return result.outcome
    }

    private func speakerDeviceID() async throws -> String {
        let endpoint = await ConnectEndpointResolver.resolve(instance: "sonos" + speaker.uuid, budget: .milliseconds(1500))
            ?? ConnectEndpoint(host: speaker.host, port: 1400, path: "/spotifyzc")
        do {
            return try await ConnectInfo.fetch(from: endpoint).deviceID
        } catch {
            throw Failure.speakerInfo("\(error)")
        }
    }
}

struct PostRecord: Sendable, Equatable {
    let host: String
    let status: Int?
    let duration: Duration
}

final class PostLog: Sendable {
    private let seen = Mutex<[PostRecord]>([])

    var all: [PostRecord] { seen.withLock { $0 } }

    func record(_ post: PostRecord) {
        seen.withLock { $0.append(post) }
    }
}
