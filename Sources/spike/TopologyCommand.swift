import Foundation
import SonosKit

enum TopologyCommand {
    static func run(arguments: [String]) async {
        let clock = ContinuousClock()
        let start = clock.now

        guard let host = await TopologyOutput.firstSpeakerHost() else {
            print("no speakers found")
            return
        }

        do {
            let groups = try await TopologyClient().zoneGroups(host: host)
            let elapsed = clock.now - start
            TopologyOutput.print(groups)
            print("\(groups.count) groups via \(host) in \(elapsed.formatted) (* = coordinator)")
        } catch {
            print("topology failed: \(error)")
        }
    }
}

extension Duration {
    var formatted: String {
        String(format: "%.3fs", Double(components.seconds) + Double(components.attoseconds) / 1e18)
    }
}
