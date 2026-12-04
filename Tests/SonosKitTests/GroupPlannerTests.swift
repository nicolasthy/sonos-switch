import Testing
@testable import SonosKit

private let a = ZoneMember(uuid: "A", roomName: "A", host: "10.0.0.1")
private let b = ZoneMember(uuid: "B", roomName: "B", host: "10.0.0.2")
private let c = ZoneMember(uuid: "C", roomName: "C", host: "10.0.0.3")
private let d = ZoneMember(uuid: "D", roomName: "D", host: "10.0.0.4")

private func group(_ coordinator: ZoneMember, _ followers: ZoneMember...) -> ZoneGroup {
    ZoneGroup(id: coordinator.uuid, coordinatorUUID: coordinator.uuid, members: [coordinator] + followers)
}

private func apply(_ plan: GroupPlan, to groups: [ZoneGroup]) -> [ZoneGroup] {
    var groups = groups
    func detach(_ member: ZoneMember) {
        guard let index = groups.firstIndex(where: { $0.members.contains(member) }) else { return }
        let old = groups[index]
        let rest = old.members.filter { $0 != member }
        if rest.isEmpty {
            groups.remove(at: index)
        } else {
            let coordinator = old.coordinatorUUID == member.uuid ? rest[0].uuid : old.coordinatorUUID
            groups[index] = ZoneGroup(id: old.id, coordinatorUUID: coordinator, members: rest)
        }
    }
    for op in plan.leaves + plan.joins {
        switch op {
        case .leave(let member):
            detach(member)
            groups.append(group(member))
        case .join(let member, let coordinatorUUID):
            detach(member)
            guard let index = groups.firstIndex(where: { $0.coordinatorUUID == coordinatorUUID }) else { continue }
            let target = groups[index]
            groups[index] = ZoneGroup(id: target.id, coordinatorUUID: target.coordinatorUUID, members: target.members + [member])
        }
    }
    return groups
}

@Suite struct GroupPlannerTests {
    struct Case: CustomTestStringConvertible {
        let name: String
        let current: [ZoneGroup]
        let target: Set<String>
        let coordinator: String
        let leaves: [GroupOp]
        let joins: [GroupOp]
        var testDescription: String { name }
    }

    static let cases: [Case] = [
        Case(name: "no-op", current: [group(a, b), group(c)], target: ["A", "B"], coordinator: "A", leaves: [], joins: []),
        Case(name: "add one", current: [group(a), group(b)], target: ["A", "B"], coordinator: "A",
             leaves: [], joins: [.join(member: b, coordinatorUUID: "A")]),
        Case(name: "add two", current: [group(a), group(b), group(c)], target: ["A", "B", "C"], coordinator: "A",
             leaves: [], joins: [.join(member: b, coordinatorUUID: "A"), .join(member: c, coordinatorUUID: "A")]),
        Case(name: "remove one", current: [group(a, b, c)], target: ["A", "B"], coordinator: "A",
             leaves: [.leave(member: c)], joins: []),
        Case(name: "coordinator was follower", current: [group(a, b)], target: ["A", "B"], coordinator: "B",
             leaves: [.leave(member: b)], joins: [.join(member: a, coordinatorUUID: "B")]),
        Case(name: "single room, coordinator with followers", current: [group(a, b, c)], target: ["A"], coordinator: "A",
             leaves: [.leave(member: b), .leave(member: c)], joins: []),
        Case(name: "single room, follower", current: [group(a, b)], target: ["B"], coordinator: "B",
             leaves: [.leave(member: b)], joins: []),
        Case(name: "coordinator already in a different group", current: [group(a, b), group(c, d)], target: ["C", "A"], coordinator: "C",
             leaves: [.leave(member: d)], joins: [.join(member: a, coordinatorUUID: "C")]),
    ]

    @Test(arguments: cases)
    func plansMinimalOps(_ testCase: Case) throws {
        let plan = try GroupPlanner.plan(current: testCase.current, target: testCase.target, coordinator: testCase.coordinator)
        #expect(plan == GroupPlan(leaves: testCase.leaves, joins: testCase.joins))
    }

    @Test(arguments: cases)
    func isIdempotent(_ testCase: Case) throws {
        let plan = try GroupPlanner.plan(current: testCase.current, target: testCase.target, coordinator: testCase.coordinator)
        let applied = apply(plan, to: testCase.current)
        let replan = try GroupPlanner.plan(current: applied, target: testCase.target, coordinator: testCase.coordinator)
        #expect(replan.isEmpty)
        let coordinatorGroup = applied.first { $0.coordinatorUUID == testCase.coordinator }
        #expect(Set(coordinatorGroup?.members.map(\.uuid) ?? []) == testCase.target)
    }

    @Test func unknownMemberThrows() {
        #expect(throws: GroupPlanError.unknownMember("Z")) {
            try GroupPlanner.plan(current: [group(a), group(b)], target: ["A", "Z"], coordinator: "A")
        }
    }

    @Test func coordinatorOutsideTargetThrows() {
        #expect(throws: GroupPlanError.coordinatorNotInTarget("C")) {
            try GroupPlanner.plan(current: [group(a), group(b), group(c)], target: ["A", "B"], coordinator: "C")
        }
    }

    @Test func ungroupAllDetachesEveryFollower() {
        let plan = GroupPlanner.ungroupAll(current: [group(a, b), group(c, d)])
        #expect(plan == GroupPlan(leaves: [.leave(member: b), .leave(member: d)]))
        #expect(GroupPlanner.ungroupAll(current: [group(a), group(b)]).isEmpty)
    }
}
