import Foundation
import SonosKit

enum GroupCommand {
    static func run(arguments: [String]) async {
        guard !arguments.isEmpty else {
            print("usage: spike group <room> <room> …   (first room is the coordinator)")
            return
        }
        await regroup { groups in
            let members = groups.flatMap(\.members)
            let resolved = try arguments.map { name in
                guard let member = members.first(where: { $0.roomName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) else {
                    throw CommandError.unknownRoom(name)
                }
                return member
            }
            return try GroupPlanner.plan(current: groups, target: Set(resolved.map(\.uuid)), coordinator: resolved[0].uuid)
        }
    }

    static func ungroup() async {
        await regroup { GroupPlanner.ungroupAll(current: $0) }
    }

    private static func regroup(_ plan: @escaping @Sendable ([ZoneGroup]) throws -> GroupPlan) async {
        guard let host = await TopologyOutput.firstSpeakerHost() else {
            print("no speakers found")
            return
        }
        do {
            let current = try await TopologyClient().zoneGroups(host: host)
            let clock = ContinuousClock()
            let start = clock.now
            let groupPlan = try plan(current)
            if groupPlan.isEmpty {
                print("no ops")
            }
            for op in groupPlan.leaves + groupPlan.joins {
                print(describe(op))
            }
            let groups = try await GroupController().execute(groupPlan, topologyHost: host) {
                (try? plan($0))?.isEmpty ?? false
            }
            let elapsed = clock.now - start
            TopologyOutput.print(groups)
            print("regroup \(elapsed.formatted)")
        } catch {
            print("group failed: \(error)")
        }
    }

    private static func describe(_ op: GroupOp) -> String {
        switch op {
        case .leave(let member): "leave \(member.roomName)"
        case .join(let member, let coordinatorUUID): "join \(member.roomName) -> \(coordinatorUUID)"
        }
    }

    private enum CommandError: Error {
        case unknownRoom(String)
    }
}
