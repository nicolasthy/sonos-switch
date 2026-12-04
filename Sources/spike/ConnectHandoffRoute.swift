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
        let privateHosts: [String]
    }

    private let provider: KeychainWebTokenProvider
    private let speaker: ZoneMember
    private let fromDeviceID: String?
    private let restore: RestorePaused
    private let volumeGuard: VolumeGuard
    private let hosts = HostLog()
    private let outcome = Mutex<Result?>(nil)

    init(provider: KeychainWebTokenProvider, speaker: ZoneMember, fromDeviceID: String?, restore: RestorePaused) {
        self.provider = provider
        self.speaker = speaker
        self.fromDeviceID = fromDeviceID
        self.restore = restore
        self.volumeGuard = VolumeGuard(controller: VolumeController(), member: speaker)
    }

    var lastResult: Result? { outcome.withLock { $0 } }

    var contactedHosts: [String] { hosts.all }

    func hasToken() async -> Bool {
        ((try? provider.load()) ?? nil) != nil
    }

    func transfer() async throws -> ConnectTransferOutcome {
        _ = try await provider.token()
        guard let fromDeviceID else { throw Failure.noSourceDevice }
        let toDeviceID = try await speakerDeviceID()

        let log = hosts
        let base = urlSessionAPITransport()
        let connect = ConnectTransfer(tokens: provider, transport: { request in
            log.record(request.url?.host() ?? "?")
            return try await base(request)
        })

        let saved = try? await volumeGuard.capture()
        let run: @Sendable () async throws -> ConnectTransferOutcome = { [restore] in
            try await connect.transfer(from: fromDeviceID, to: toDeviceID, restore: restore)
        }
        let outcome: ConnectTransferOutcome
        var actions: [VolumeGuardAction] = []
        if let saved {
            let guarded = try await volumeGuard.protect(saved: saved, during: run, settleAfter: \.isSuccess)
            outcome = guarded.value
            actions = guarded.actions
        } else {
            outcome = try await run()
        }
        let result = Result(
            guardActions: actions,
            guardSkipped: saved == nil ? "could not read speaker volume, guard skipped" : nil,
            privateHosts: hosts.all
        )
        self.outcome.withLock { $0 = result }
        return outcome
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

final class HostLog: Sendable {
    private let seen = Mutex<[String]>([])

    var all: [String] { seen.withLock { $0 } }

    func record(_ host: String) {
        seen.withLock { $0.append(host) }
    }
}
