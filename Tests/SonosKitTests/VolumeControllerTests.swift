import Foundation
import Synchronization
import Testing
@testable import SonosKit

private final class Recorder: Sendable {
    private let seen = Mutex<[URLRequest]>([])
    private let status: Int

    init(status: Int = 200) { self.status = status }

    var requests: [URLRequest] { seen.withLock { $0 } }

    func makeClient() -> SOAPClient {
        SOAPClient { [self] request in
            seen.withLock { $0.append(request) }
            let action = request.value(forHTTPHeaderField: "SOAPACTION") ?? ""
            let body = action.contains("GetGroupVolume") || action.contains("GetVolume") ? "<CurrentVolume>42</CurrentVolume>" : ""
            return (Data(Fixtures.soapResponse(action: "x", service: SonosService.renderingControl.urn, body: body).utf8), status)
        }
    }
}

private func body(_ request: URLRequest) -> String {
    String(decoding: request.httpBody ?? Data(), as: UTF8.self)
}

@Suite struct VolumeTests {
    @Test(arguments: [
        ("-5", 0, -5), ("0", 0, 0), ("55", 55, 55), ("100", 100, 100), ("101", 100, 101), ("250", 100, 250),
    ])
    func clampsToRange(text: String, expected: Int, requested: Int) throws {
        let parsed = try Volume.parse(text)
        #expect(parsed.volume.value == expected)
        #expect(parsed.requested == requested)
    }

    @Test(arguments: ["abc", "", "12.5", "1e2", " 7"])
    func rejectsNonIntegers(text: String) {
        #expect(throws: VolumeError.notAnInteger(text)) { try Volume.parse(text) }
    }
}

@Suite struct VolumeControllerTests {
    private let living = ZoneMember(uuid: "RINCON_AAA01400", roomName: "Living", host: "10.0.0.1")
    private let kitchen = ZoneMember(uuid: "RINCON_BBB01400", roomName: "Kitchen", host: "10.0.0.2")

    private var group: ZoneGroup {
        ZoneGroup(id: "g", coordinatorUUID: living.uuid, members: [kitchen, living])
    }

    @Test func setRoomVolumeEncodesRenderingControlRequestForMemberHost() async throws {
        let recorder = Recorder()
        try await VolumeController(soap: recorder.makeClient()).setRoomVolume(kitchen, Volume(clamping: 17))

        let request = try #require(recorder.requests.first)
        #expect(recorder.requests.count == 1)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://10.0.0.2:1400/MediaRenderer/RenderingControl/Control")
        #expect(request.value(forHTTPHeaderField: "SOAPACTION") == "\"urn:schemas-upnp-org:service:RenderingControl:1#SetVolume\"")
        #expect(body(request).contains("<u:SetVolume xmlns:u=\"urn:schemas-upnp-org:service:RenderingControl:1\"><InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>17</DesiredVolume></u:SetVolume>"))
    }

    @Test(arguments: [(true, "1"), (false, "0")])
    func setRoomMutedEncodesRenderingControlRequest(muted: Bool, wire: String) async throws {
        let recorder = Recorder()
        try await VolumeController(soap: recorder.makeClient()).setRoomMuted(kitchen, muted)

        let request = try #require(recorder.requests.first)
        #expect(request.url?.absoluteString == "http://10.0.0.2:1400/MediaRenderer/RenderingControl/Control")
        #expect(request.value(forHTTPHeaderField: "SOAPACTION") == "\"urn:schemas-upnp-org:service:RenderingControl:1#SetMute\"")
        #expect(body(request).contains("<u:SetMute xmlns:u=\"urn:schemas-upnp-org:service:RenderingControl:1\"><InstanceID>0</InstanceID><Channel>Master</Channel><DesiredMute>\(wire)</DesiredMute></u:SetMute>"))
    }

    @Test func setGroupVolumeEncodesGroupRenderingControlRequestForCoordinatorHost() async throws {
        let recorder = Recorder()
        try await VolumeController(soap: recorder.makeClient()).setGroupVolume(group, Volume(clamping: 64))

        let request = try #require(recorder.requests.first)
        #expect(recorder.requests.count == 1)
        #expect(request.url?.absoluteString == "http://10.0.0.1:1400/MediaRenderer/GroupRenderingControl/Control")
        #expect(request.value(forHTTPHeaderField: "SOAPACTION") == "\"urn:schemas-upnp-org:service:GroupRenderingControl:1#SetGroupVolume\"")
        #expect(body(request).contains("<u:SetGroupVolume xmlns:u=\"urn:schemas-upnp-org:service:GroupRenderingControl:1\"><InstanceID>0</InstanceID><DesiredVolume>64</DesiredVolume></u:SetGroupVolume>"))
    }

    @Test func readsGoToTheSameHostsAsWrites() async throws {
        let recorder = Recorder()
        let controller = VolumeController(soap: recorder.makeClient())
        #expect(try await controller.roomVolume(kitchen).value == 42)
        #expect(try await controller.groupVolume(group).value == 42)

        #expect(recorder.requests.map { $0.url?.host() } == ["10.0.0.2", "10.0.0.1"])
        #expect(recorder.requests.map { $0.value(forHTTPHeaderField: "SOAPACTION") } == [
            "\"urn:schemas-upnp-org:service:RenderingControl:1#GetVolume\"",
            "\"urn:schemas-upnp-org:service:GroupRenderingControl:1#GetGroupVolume\"",
        ])
    }

    @Test func failingRoomSetSurfacesError() async {
        let controller = VolumeController(soap: Recorder(status: 500).makeClient())
        await #expect(throws: SOAPError.self) {
            try await controller.setRoomVolume(kitchen, Volume(clamping: 10))
        }
    }

    @Test func faultingGroupSetSurfacesError() async {
        let soap = SOAPClient { _ in (Data(Fixtures.upnpFault.utf8), 500) }
        await #expect(throws: SOAPError.fault(code: "701", description: "ERROR_AV_UPNP_AVT_INVALID_TRANSITION")) {
            try await VolumeController(soap: soap).setGroupVolume(group, Volume(clamping: 10))
        }
    }

    @Test func groupWithoutCoordinatorThrowsAndSendsNothing() async {
        let recorder = Recorder()
        let orphan = ZoneGroup(id: "g", coordinatorUUID: "missing", members: [kitchen])
        await #expect(throws: VolumeError.noCoordinator(groupID: "g")) {
            try await VolumeController(soap: recorder.makeClient()).setGroupVolume(orphan, Volume(clamping: 10))
        }
        #expect(recorder.requests.isEmpty)
    }
}
