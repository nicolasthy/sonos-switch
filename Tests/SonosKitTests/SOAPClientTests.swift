import Foundation
import Testing
@testable import SonosKit

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { stored } }
    func record(_ request: URLRequest) { lock.withLock { stored.append(request) } }
}

@Suite struct SOAPClientTests {
    @Test func buildsRequestWithActionHeaderPathAndEscapedArguments() async throws {
        let recorder = Recorder()
        let client = SOAPClient { request in
            recorder.record(request)
            return (Data(Fixtures.soapResponse(action: "SetAVTransportURI", service: SonosService.avTransport.urn, body: "").utf8), 200)
        }

        try await client.call(
            host: "10.0.0.1",
            service: .avTransport,
            action: "SetAVTransportURI",
            arguments: [("InstanceID", "0"), ("CurrentURI", "x-rincon:RINCON_A&B"), ("CurrentURIMetaData", "")]
        )

        let request = try #require(recorder.requests.first)
        #expect(request.url?.absoluteString == "http://10.0.0.1:1400/MediaRenderer/AVTransport/Control")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "SOAPACTION") == "\"urn:schemas-upnp-org:service:AVTransport:1#SetAVTransportURI\"")
        let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
        #expect(body.contains("<u:SetAVTransportURI xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\">"))
        #expect(body.contains("<CurrentURI>x-rincon:RINCON_A&amp;B</CurrentURI>"))
        #expect(body.contains("<CurrentURIMetaData></CurrentURIMetaData>"))
    }

    @Test func returnsResponseFieldsByName() async throws {
        let body = "<CurrentVolume>42</CurrentVolume>"
        let client = SOAPClient { _ in
            (Data(Fixtures.soapResponse(action: "GetVolume", service: SonosService.renderingControl.urn, body: body).utf8), 200)
        }
        let fields = try await client.call(host: "h", service: .renderingControl, action: "GetVolume")
        #expect(fields["CurrentVolume"] == "42")
    }

    @Test func upnpFaultSurfacesCodeAndDescription() async {
        let client = SOAPClient { _ in (Data(Fixtures.upnpFault.utf8), 500) }
        await #expect(throws: SOAPError.fault(code: "701", description: "ERROR_AV_UPNP_AVT_INVALID_TRANSITION")) {
            try await client.call(host: "h", service: .avTransport, action: "Play")
        }
    }

    @Test func nonSuccessWithoutFaultThrowsStatus() async {
        let client = SOAPClient { _ in (Data("<html/>".utf8), 404) }
        await #expect(throws: SOAPError.httpStatus(404)) {
            try await client.call(host: "h", service: .avTransport, action: "Play")
        }
    }

    @Test func topologyClientDecodesEntityEncodedState() async throws {
        let escaped = Fixtures.standaloneZoneGroupState
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let response = Fixtures.soapResponse(
            action: "GetZoneGroupState",
            service: SonosService.zoneGroupTopology.urn,
            body: "<ZoneGroupState>\(escaped)</ZoneGroupState>"
        )
        let topology = TopologyClient(soap: SOAPClient { _ in (Data(response.utf8), 200) })
        let groups = try await topology.zoneGroups(host: "10.0.0.1")
        #expect(groups.map { $0.coordinator?.roomName } == ["Séjour", "Bureau"])
    }
}
