import Foundation
import Testing
@testable import SonosKit

private let account = SonosSpotifyAccount(sid: 9, serviceType: 2311, serialNumber: 2)
private let accountWithoutSerial = SonosSpotifyAccount(sid: 9, serviceType: 2311, serialNumber: nil)

private let serviceList = """
<Services SchemaVersion="1"><Service Id="2" Name="Deezer" Version="1.1" Capabilities="1"><Policy Auth="AppLink"/></Service>\
<Service Id="9" Name="Spotify" Version="1.1" Uri="https://spotify-v5.ws.sonos.com/smapi" ContainerType="MService" Capabilities="30476819"><Policy Auth="AppLink" PollInterval="60"/></Service>\
<Service Id="204" Name="Apple Music" Version="1.1" Capabilities="1"><Policy Auth="AppLink"/></Service></Services>
"""

private let accountsXML = """
<ZPSupportInfo><Accounts><Account Type="2311" SerialNum="2"><UN>REDACTED</UN><MD>1</MD><NN>REDACTED</NN><OADevID></OADevID><Key>REDACTED</Key></Account>\
<Account Type="52231" SerialNum="7"><UN>REDACTED</UN></Account></Accounts></ZPSupportInfo>
"""

private let queueDIDL = """
<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">\
<item id="Q:0/1" parentID="Q:0" restricted="true"><res protocolInfo="sonos.com-spotify:*:audio/x-spotify:*" duration="0:03:13">x-sonos-spotify:spotify%3atrack%3a1O8jgjoGRcRwcD4QPQbz8S?sid=9&amp;flags=8232&amp;sn=2</res><dc:title>Talk of the Town</dc:title><upnp:class>object.item.audioItem.musicTrack</upnp:class></item>\
<item id="Q:0/2" parentID="Q:0" restricted="true"><res protocolInfo="sonos.com-spotify:*:audio/x-spotify:*" duration="0:03:21">x-sonos-spotify:spotify%3atrack%3a2SGyf0hCuB81F85cHXuRjl?sid=9&amp;flags=8232&amp;sn=2</res><dc:title>So Cold</dc:title><upnp:class>object.item.audioItem.musicTrack</upnp:class></item>\
<item id="Q:0/3" parentID="Q:0" restricted="true"><res>x-sonosapi-radio:other</res><dc:title>Not Spotify</dc:title></item></DIDL-Lite>
"""

@Suite struct SonosSpotifyTests {
    @Test func trackURIPercentEncodesColonsAndOrdersQuery() {
        #expect(SonosSpotifyURI.track(id: "ABC", account: account) == "x-sonos-spotify:spotify%3atrack%3aABC?sid=9&flags=8232&sn=2")
    }

    @Test func trackURIOmitsSerialWhenUnknown() {
        #expect(SonosSpotifyURI.track(id: "ABC", account: accountWithoutSerial) == "x-sonos-spotify:spotify%3atrack%3aABC?sid=9&flags=8232")
    }

    @Test func containerURIsUseCpcontainerAndKindPrefix() {
        #expect(SonosSpotifyURI.container(.playlist, id: "P1", account: account) == "x-rincon-cpcontainer:1006206cspotify%3aplaylist%3aP1?sid=9&flags=8300&sn=2")
        #expect(SonosSpotifyURI.container(.album, id: "A1", account: account) == "x-rincon-cpcontainer:1004206cspotify%3aalbum%3aA1?sid=9&flags=8300&sn=2")
    }

    @Test func didlCarriesIdClassAndServiceDescriptor() {
        let track = SpotifyDIDL.track(id: "ABC", account: account)
        #expect(track.contains(#"<item id="00032020spotify%3atrack%3aABC" parentID="-1" restricted="true">"#))
        #expect(track.contains("<upnp:class>object.item.audioItem.musicTrack</upnp:class>"))
        #expect(track.contains(#"<desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">SA_RINCON2311_X_#Svc2311-0-Token</desc>"#))
        let playlist = SpotifyDIDL.container(.playlist, id: "P1", account: account)
        #expect(playlist.contains(#"id="1006206cspotify%3aplaylist%3aP1""#))
        #expect(playlist.contains("object.container.playlistContainer"))
        #expect(SpotifyDIDL.container(.album, id: "A1", account: account).contains("object.container.musicAlbum"))
    }

    @Test func didlIsXMLEscapedInTheSOAPArgument() async throws {
        let recorder = BodyRecorder()
        let client = SOAPClient { request in
            recorder.set(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
            return (Data(Fixtures.soapResponse(action: "AddURIToQueue", service: SonosService.avTransport.urn, body: "<NumTracksAdded>1</NumTracksAdded>").utf8), 200)
        }
        try await client.call(host: "h", service: .avTransport, action: "AddURIToQueue", arguments: [("EnqueuedURIMetaData", SpotifyDIDL.track(id: "ABC", account: account))])
        let body = recorder.value
        #expect(body.contains("&lt;DIDL-Lite xmlns:dc=&quot;http://purl.org/dc/elements/1.1/&quot;"))
        #expect(!body.contains("<DIDL-Lite"))
        #expect(body.contains("#Svc2311-0-Token&lt;/desc&gt;"))
    }

    @Test func parsesSpotifySIDFromServiceList() {
        #expect(SonosSpotifyParser.spotifySID(inServiceList: serviceList) == 9)
        #expect(SonosSpotifyParser.spotifySID(inServiceList: "<Services><Service Id=\"2\" Name=\"Deezer\"/></Services>") == nil)
        #expect(SonosSpotifyParser.spotifySID(inServiceList: "not xml") == nil)
    }

    @Test func serviceTypeDerivesFromSID() {
        #expect(SonosSpotifyAccount.serviceType(forSID: 9) == 2311)
        #expect(SonosSpotifyAccount.serviceType(forSID: 12) == 3079)
    }

    @Test func parsesSerialOnlyForSpotifyAccounts() {
        #expect(SonosSpotifyParser.spotifySerialNumber(inAccounts: accountsXML) == 2)
        #expect(SonosSpotifyParser.spotifySerialNumber(inAccounts: "<ZPSupportInfo></ZPSupportInfo>") == nil)
        #expect(SonosSpotifyParser.spotifySerialNumber(inAccounts: #"<ZPSupportInfo><Account Type="52231" SerialNum="7"/></ZPSupportInfo>"#) == nil)
    }

    @Test func queueItemsCarryPositionAndSpotifyTrackID() {
        let items = SonosQueueParser.items(queueDIDL, firstPosition: 101)
        #expect(items.map(\.position) == [101, 102, 103])
        #expect(items.map(\.spotifyTrackID) == ["1O8jgjoGRcRwcD4QPQbz8S", "2SGyf0hCuB81F85cHXuRjl", nil])
        #expect(items[0].title == "Talk of the Town")
    }

    @Test func readsAccountFromSpeakerWithoutSerial() async throws {
        let escaped = Fixtures.escapeXML(serviceList)
        let client = SOAPClient { request in
            if request.url?.path == "/status/accounts" { return (Data("<ZPSupportInfo></ZPSupportInfo>".utf8), 200) }
            return (Data(Fixtures.soapResponse(action: "ListAvailableServices", service: SonosService.musicServices.urn, body: "<AvailableServiceDescriptorList>\(escaped)</AvailableServiceDescriptorList>").utf8), 200)
        }
        let read = try await SonosSpotifyAccount.read(host: "h", soap: client)
        #expect(read == SonosSpotifyAccount(sid: 9, serviceType: 2311, serialNumber: nil))
    }
}

private final class BodyRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = ""
    var value: String { lock.withLock { stored } }
    func set(_ text: String) { lock.withLock { stored = text } }
}
