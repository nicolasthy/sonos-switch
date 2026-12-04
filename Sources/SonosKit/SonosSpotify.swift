import Foundation

public struct SonosSpotifyAccount: Sendable, Equatable {
    public let sid: Int
    public let serviceType: Int
    public let serialNumber: Int?

    public init(sid: Int, serviceType: Int, serialNumber: Int?) {
        self.sid = sid
        self.serviceType = serviceType
        self.serialNumber = serialNumber
    }

    public static func serviceType(forSID sid: Int) -> Int { sid * 256 + 7 }
}

public enum SonosSpotifyParser {
    public static func spotifySID(inServiceList xml: String) -> Int? {
        let collector = ServiceCollector()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = collector
        guard parser.parse() else { return nil }
        return collector.spotifySID
    }

    public static func spotifySerialNumber(inAccounts xml: String) -> Int? {
        let collector = AccountCollector()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = collector
        guard parser.parse() else { return nil }
        return collector.serial
    }

    private final class ServiceCollector: NSObject, XMLParserDelegate {
        var spotifySID: Int?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            guard elementName == "Service", attributes["Name"] == "Spotify", spotifySID == nil else { return }
            spotifySID = attributes["Id"].flatMap { Int($0) }
        }
    }

    private final class AccountCollector: NSObject, XMLParserDelegate {
        var serial: Int?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            guard elementName == "Account", serial == nil,
                  let type = attributes["Type"].flatMap({ Int($0) }),
                  type == SonosSpotifyAccount.serviceType(forSID: 9) || type == SonosSpotifyAccount.serviceType(forSID: 12)
            else { return }
            serial = attributes["SerialNum"].flatMap { Int($0) }
        }
    }
}

public enum SonosSpotifyURI {
    public enum Container: String, Sendable {
        case playlist, album
    }

    public static let trackFlags = 8232
    public static let containerFlags = 8300

    public static func track(id: String, account: SonosSpotifyAccount) -> String {
        "x-sonos-spotify:\(encoded("track", id))?\(query(account, flags: trackFlags))"
    }

    public static func container(_ kind: Container, id: String, account: SonosSpotifyAccount) -> String {
        "x-rincon-cpcontainer:\(itemID(container: kind, id: id))?\(query(account, flags: containerFlags))"
    }

    public static func itemID(container kind: Container, id: String) -> String {
        let prefix = switch kind {
        case .playlist: "1006206c"
        case .album: "1004206c"
        }
        return prefix + encoded(kind.rawValue, id)
    }

    public static func itemID(trackID id: String) -> String {
        "00032020" + encoded("track", id)
    }

    static func encoded(_ kind: String, _ id: String) -> String {
        "spotify%3a\(kind)%3a\(id)"
    }

    private static func query(_ account: SonosSpotifyAccount, flags: Int) -> String {
        var parts = ["sid=\(account.sid)", "flags=\(flags)"]
        if let serial = account.serialNumber { parts.append("sn=\(serial)") }
        return parts.joined(separator: "&")
    }
}

public enum SpotifyDIDL {
    public static func track(id: String, account: SonosSpotifyAccount) -> String {
        item(id: SonosSpotifyURI.itemID(trackID: id), parentID: "-1", upnpClass: "object.item.audioItem.musicTrack", account: account)
    }

    public static func container(_ kind: SonosSpotifyURI.Container, id: String, account: SonosSpotifyAccount) -> String {
        let upnpClass = switch kind {
        case .playlist: "object.container.playlistContainer"
        case .album: "object.container.musicAlbum"
        }
        return item(id: SonosSpotifyURI.itemID(container: kind, id: id), parentID: "-1", upnpClass: upnpClass, account: account)
    }

    private static func item(id: String, parentID: String, upnpClass: String, account: SonosSpotifyAccount) -> String {
        let type = account.serviceType
        return """
        <DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">\
        <item id="\(id)" parentID="\(parentID)" restricted="true"><dc:title></dc:title><upnp:class>\(upnpClass)</upnp:class>\
        <desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">SA_RINCON\(type)_X_#Svc\(type)-0-Token</desc></item></DIDL-Lite>
        """
    }
}

public struct SonosQueueItem: Sendable, Equatable {
    public let position: Int
    public let title: String
    public let spotifyTrackID: String?
}

public enum SonosQueueParser {
    public static func items(_ didl: String, firstPosition: Int) -> [SonosQueueItem] {
        let collector = Collector(firstPosition: firstPosition)
        let parser = XMLParser(data: Data(didl.utf8))
        parser.delegate = collector
        parser.parse()
        return collector.items
    }

    private final class Collector: NSObject, XMLParserDelegate {
        var items: [SonosQueueItem] = []
        private var next: Int
        private var element = ""
        private var title = ""
        private var resource = ""

        init(firstPosition: Int) {
            next = firstPosition
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            element = elementName
            if elementName == "item" {
                title = ""
                resource = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            switch element {
            case "dc:title": title += string
            case "res": resource += string
            default: break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            element = ""
            guard elementName == "item" else { return }
            items.append(SonosQueueItem(position: next, title: title, spotifyTrackID: Self.trackID(resource)))
            next += 1
        }

        private static func trackID(_ resource: String) -> String? {
            let marker = "spotify%3atrack%3a"
            guard let range = resource.range(of: marker) else { return nil }
            return String(resource[range.upperBound...].prefix { $0 != "?" })
        }
    }
}

public enum SonosSpotifyAccountError: Error, Equatable {
    case spotifyNotAvailable
}

extension SonosSpotifyAccount {
    public static func read(host: String, soap: SOAPClient = SOAPClient()) async throws -> SonosSpotifyAccount {
        async let services = soap.call(host: host, service: .musicServices, action: "ListAvailableServices")
        async let accounts = soap.get(host: host, path: "/status/accounts")
        guard let sid = SonosSpotifyParser.spotifySID(inServiceList: try await services["AvailableServiceDescriptorList"] ?? "") else {
            throw SonosSpotifyAccountError.spotifyNotAvailable
        }
        let serial = try? SonosSpotifyParser.spotifySerialNumber(inAccounts: await accounts)
        return SonosSpotifyAccount(sid: sid, serviceType: serviceType(forSID: sid), serialNumber: serial)
    }
}
