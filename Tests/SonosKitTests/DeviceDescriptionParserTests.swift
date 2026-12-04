import Foundation
import Testing
@testable import SonosKit

@Suite struct DeviceDescriptionParserTests {
    static let xml = """
    <?xml version="1.0" encoding="utf-8" ?>
    <root xmlns="urn:schemas-upnp-org:device-1-0">
      <specVersion><major>1</major><minor>0</minor></specVersion>
      <device>
        <deviceType>urn:schemas-upnp-org:device:ZonePlayer:1</deviceType>
        <friendlyName>192.168.1.19 - Sonos Beam</friendlyName>
        <manufacturer>Sonos, Inc.</manufacturer>
        <modelName>Sonos Beam</modelName>
        <UDN>uuid:RINCON_38420BF7C4CC01400</UDN>
        <roomName>Séjour</roomName>
        <deviceList>
          <device>
            <deviceType>urn:schemas-upnp-org:device:MediaServer:1</deviceType>
            <UDN>uuid:RINCON_38420BF7C4CC01400_MS</UDN>
          </device>
        </deviceList>
      </device>
    </root>
    """

    @Test func parsesRoomUuidAndModel() throws {
        let description = try DeviceDescriptionParser.parse(Data(Self.xml.utf8))
        #expect(description == DeviceDescription(roomName: "Séjour", uuid: "RINCON_38420BF7C4CC01400", modelName: "Sonos Beam"))
    }

    @Test func missingRoomNameThrows() {
        let xml = Self.xml.replacingOccurrences(of: "<roomName>Séjour</roomName>", with: "")
        #expect(throws: DeviceDescriptionError.missingField("roomName")) {
            try DeviceDescriptionParser.parse(Data(xml.utf8))
        }
    }

    @Test func garbageThrowsMalformed() {
        #expect(throws: DeviceDescriptionError.malformed) {
            try DeviceDescriptionParser.parse(Data("not xml".utf8))
        }
    }
}
