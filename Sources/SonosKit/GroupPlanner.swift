public enum GroupOp: Sendable, Hashable {
    case join(member: ZoneMember, coordinatorUUID: String)
    case leave(member: ZoneMember)
}

public struct GroupPlan: Sendable, Hashable {
    public let leaves: [GroupOp]
    public let joins: [GroupOp]

    public var isEmpty: Bool { leaves.isEmpty && joins.isEmpty }

    public init(leaves: [GroupOp] = [], joins: [GroupOp] = []) {
        self.leaves = leaves
        self.joins = joins
    }
}

public enum GroupPlanError: Error, Equatable {
    case unknownMember(String)
    case coordinatorNotInTarget(String)
}

public enum GroupPlanner {
    public static func plan(current: [ZoneGroup], target: Set<String>, coordinator: String) throws -> GroupPlan {
        guard target.contains(coordinator) else { throw GroupPlanError.coordinatorNotInTarget(coordinator) }
        let known = Set(current.flatMap(\.members).map(\.uuid))
        if let unknown = target.sorted().first(where: { !known.contains($0) }) {
            throw GroupPlanError.unknownMember(unknown)
        }
        guard let group = current.first(where: { $0.members.contains { $0.uuid == coordinator } }),
              let coordinatorMember = group.members.first(where: { $0.uuid == coordinator })
        else { throw GroupPlanError.unknownMember(coordinator) }

        var leaves: [GroupOp] = []
        var following = Set<String>()
        if group.coordinatorUUID == coordinator {
            for member in group.members where member.uuid != coordinator {
                if target.contains(member.uuid) {
                    following.insert(member.uuid)
                } else {
                    leaves.append(.leave(member: member))
                }
            }
        } else {
            leaves.append(.leave(member: coordinatorMember))
        }

        let joins = current.flatMap(\.members)
            .filter { target.contains($0.uuid) && $0.uuid != coordinator && !following.contains($0.uuid) }
            .map { GroupOp.join(member: $0, coordinatorUUID: coordinator) }
        return GroupPlan(leaves: leaves, joins: joins)
    }

    public static func ungroupAll(current: [ZoneGroup]) -> GroupPlan {
        let leaves = current.flatMap { group in
            group.members.filter { $0.uuid != group.coordinatorUUID }.map { GroupOp.leave(member: $0) }
        }
        return GroupPlan(leaves: leaves)
    }
}
