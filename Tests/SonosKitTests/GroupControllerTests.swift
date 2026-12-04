import Foundation
import Testing
@testable import SonosKit

private actor Log {
    private(set) var events: [String] = []
    private(set) var requests: [URLRequest] = []

    func record(_ event: String, _ request: URLRequest? = nil) {
        events.append(event)
        if let request { requests.append(request) }
    }
}

@Suite struct GroupControllerTests {
    @Test func leavesFinishBeforeJoinsStartAndRequestsTargetMemberHosts() async throws {
        let log = Log()
        let escapedState = Fixtures.standaloneZoneGroupState
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let soap = SOAPClient { request in
            let action = request.value(forHTTPHeaderField: "SOAPACTION") ?? ""
            let host = request.url?.host() ?? ""
            if action.contains("GetZoneGroupState") {
                await log.record("topology")
                let body = Fixtures.soapResponse(
                    action: "GetZoneGroupState",
                    service: SonosService.zoneGroupTopology.urn,
                    body: "<ZoneGroupState>\(escapedState)</ZoneGroupState>"
                )
                return (Data(body.utf8), 200)
            }
            let name = action.contains("BecomeCoordinatorOfStandaloneGroup") ? "leave" : "join"
            await log.record("start \(name) \(host)", request)
            try await Task.sleep(for: .milliseconds(50))
            await log.record("end \(name) \(host)")
            return (Data(Fixtures.soapResponse(action: name, service: SonosService.avTransport.urn, body: "").utf8), 200)
        }

        let a = ZoneMember(uuid: "A", roomName: "A", host: "10.0.0.1")
        let b = ZoneMember(uuid: "B", roomName: "B", host: "10.0.0.2")
        let c = ZoneMember(uuid: "C", roomName: "C", host: "10.0.0.3")
        let plan = GroupPlan(
            leaves: [.leave(member: a), .leave(member: b)],
            joins: [.join(member: c, coordinatorUUID: "RINCON_X")]
        )

        let groups = try await GroupController(soap: soap).execute(plan, topologyHost: "10.0.0.1") { _ in true }
        #expect(groups.count == 2)

        let events = await log.events
        let lastLeaveEnd = try #require(events.lastIndex { $0.hasPrefix("end leave") })
        let joinStart = try #require(events.firstIndex { $0.hasPrefix("start join") })
        let firstLeaveEnd = try #require(events.firstIndex { $0.hasPrefix("end leave") })
        let lastLeaveStart = try #require(events.lastIndex { $0.hasPrefix("start leave") })
        #expect(lastLeaveStart < firstLeaveEnd)
        #expect(lastLeaveEnd < joinStart)
        #expect(events.last == "topology")

        let requests = await log.requests
        let leaves = requests.filter { $0.value(forHTTPHeaderField: "SOAPACTION")?.contains("BecomeCoordinatorOfStandaloneGroup") == true }
        #expect(Set(leaves.compactMap { $0.url?.host() }) == ["10.0.0.1", "10.0.0.2"])
        let leaveBody = String(decoding: try #require(leaves.first?.httpBody), as: UTF8.self)
        #expect(leaveBody.contains("<u:BecomeCoordinatorOfStandaloneGroup xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"><InstanceID>0</InstanceID>"))

        let join = try #require(requests.first { $0.value(forHTTPHeaderField: "SOAPACTION")?.contains("SetAVTransportURI") == true })
        #expect(join.url?.absoluteString == "http://10.0.0.3:1400/MediaRenderer/AVTransport/Control")
        let joinBody = String(decoding: try #require(join.httpBody), as: UTF8.self)
        #expect(joinBody.contains("<InstanceID>0</InstanceID><CurrentURI>x-rincon:RINCON_X</CurrentURI><CurrentURIMetaData></CurrentURIMetaData>"))
    }

    @Test func pollsTopologyUntilSettled() async throws {
        let reads = Log()
        let escaped = Fixtures.standaloneZoneGroupState
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let soap = SOAPClient { _ in
            await reads.record("topology")
            let body = Fixtures.soapResponse(
                action: "GetZoneGroupState",
                service: SonosService.zoneGroupTopology.urn,
                body: "<ZoneGroupState>\(escaped)</ZoneGroupState>"
            )
            return (Data(body.utf8), 200)
        }
        let seen = Counter()
        _ = try await GroupController(soap: soap).execute(GroupPlan(), topologyHost: "h") { _ in
            seen.next() >= 3
        }
        #expect(await reads.events.count == 3)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { value += 1; return value } }
}
