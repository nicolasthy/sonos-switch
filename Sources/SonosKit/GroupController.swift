public struct GroupController: Sendable {
    private let soap: SOAPClient
    private let topology: TopologyClient

    public init(soap: SOAPClient = SOAPClient()) {
        self.soap = soap
        self.topology = TopologyClient(soap: soap)
    }

    public func execute(
        _ plan: GroupPlan,
        topologyHost: String,
        timeout: Duration = .seconds(3),
        settled: @Sendable ([ZoneGroup]) -> Bool
    ) async throws -> [ZoneGroup] {
        try await run(plan.leaves)
        try await run(plan.joins)

        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while true {
            let groups = try await topology.zoneGroups(host: topologyHost)
            if settled(groups) || clock.now >= deadline { return groups }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    private func run(_ ops: [GroupOp]) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for op in ops {
                group.addTask { try await perform(op) }
            }
            try await group.waitForAll()
        }
    }

    private func perform(_ op: GroupOp) async throws {
        switch op {
        case .leave(let member):
            try await soap.call(
                host: member.host,
                service: .avTransport,
                action: "BecomeCoordinatorOfStandaloneGroup",
                arguments: [("InstanceID", "0")]
            )
        case .join(let member, let coordinatorUUID):
            try await soap.call(
                host: member.host,
                service: .avTransport,
                action: "SetAVTransportURI",
                arguments: [("InstanceID", "0"), ("CurrentURI", "x-rincon:\(coordinatorUUID)"), ("CurrentURIMetaData", "")]
            )
        }
    }
}
