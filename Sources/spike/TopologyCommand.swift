import Foundation
import SonosKit

enum TopologyCommand {
    static func run(arguments: [String]) async {
        let clock = ContinuousClock()
        let start = clock.now

        var anyHost: String?
        for await speaker in SonosDiscovery().speakers() {
            anyHost = speaker.host
            break
        }
        guard let host = anyHost else {
            print("no speakers found")
            return
        }

        do {
            let groups = try await TopologyClient().zoneGroups(host: host)
            let elapsed = clock.now - start
            for group in groups {
                let names = group.members.map { member in
                    member.uuid == group.coordinatorUUID ? "\(member.roomName)*" : member.roomName
                }
                print("[\(group.members.count)] \(names.joined(separator: ", "))   coordinator \(group.coordinatorUUID)")
            }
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
