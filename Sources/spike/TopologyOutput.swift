import Foundation
import SonosKit

enum TopologyOutput {
    static func firstSpeakerHost() async -> String? {
        for await speaker in SonosDiscovery().speakers() {
            return speaker.host
        }
        return nil
    }

    static func member(named name: String, in members: [ZoneMember]) -> ZoneMember? {
        members.first { $0.roomName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    static func print(_ groups: [ZoneGroup]) {
        for group in groups {
            let names = group.members.map { member in
                member.uuid == group.coordinatorUUID ? "\(member.roomName)*" : member.roomName
            }
            Swift.print("[\(group.members.count)] \(names.joined(separator: ", "))   coordinator \(group.coordinatorUUID)")
        }
    }
}
