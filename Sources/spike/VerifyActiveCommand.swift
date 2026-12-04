import Foundation
import SpotifyKit

enum VerifyActiveCommand {
    static func run(arguments: [String], api: SpotifyAPI) async throws {
        guard let room = arguments.first else {
            print("usage: spike spotify verify-active <room> [--seconds <n>]")
            return
        }
        let seconds = arguments.firstIndex(of: "--seconds").flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil } ?? 4
        let verification = ConnectVerification(target: room, readPlayer: { try await api.playerState() }, deadline: .seconds(seconds))
        let result = try await verification.run()
        switch result {
        case .effective(let after): print("effective after \(after.formatted)")
        case .notEffective: print("not effective after \(Duration.seconds(seconds).formatted)")
        }
        print("active device: \(try await api.playerState()?.device.name ?? "none")")
    }
}
