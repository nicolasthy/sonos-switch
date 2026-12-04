import Testing
@testable import SonosKit

@Suite struct SSDPResponseTests {
    @Test func parsesZonePlayerReply() throws {
        let datagram = [
            "HTTP/1.1 200 OK",
            "CACHE-CONTROL: max-age = 1800",
            "EXT:",
            "LOCATION: http://192.168.1.19:1400/xml/device_description.xml",
            "SERVER: Linux UPnP/1.0 Sonos/85.0-64200 (ZPS13)",
            "ST: urn:schemas-upnp-org:device:ZonePlayer:1",
            "USN: uuid:RINCON_38420BF7C4CC01400::urn:schemas-upnp-org:device:ZonePlayer:1",
            "", "",
        ].joined(separator: "\r\n")

        let response = try #require(SSDPResponse(datagram: datagram))
        #expect(response.host == "192.168.1.19")
        #expect(response.usn == "uuid:RINCON_38420BF7C4CC01400::urn:schemas-upnp-org:device:ZonePlayer:1")
    }

    @Test func headerNamesAreCaseInsensitive() throws {
        let datagram = "HTTP/1.1 200 OK\r\nLocation: http://10.0.0.5:1400/xml/device_description.xml\r\n\r\n"
        #expect(SSDPResponse(datagram: datagram)?.host == "10.0.0.5")
    }

    @Test func rejectsNonResponses() {
        #expect(SSDPResponse(datagram: "NOTIFY * HTTP/1.1\r\nLOCATION: http://10.0.0.5:1400/x\r\n\r\n") == nil)
        #expect(SSDPResponse(datagram: "HTTP/1.1 200 OK\r\nST: x\r\n\r\n") == nil)
    }

    @Test func searchRequestTargetsZonePlayer() {
        #expect(SSDPResponse.searchRequest.contains("ST: urn:schemas-upnp-org:device:ZonePlayer:1"))
        #expect(SSDPResponse.searchRequest.hasSuffix("\r\n\r\n"))
    }
}
