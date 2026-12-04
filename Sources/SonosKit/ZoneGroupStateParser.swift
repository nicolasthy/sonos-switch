import Foundation

public enum ZoneGroupStateParser {
    public static func parse(_ xml: String) throws -> [ZoneGroup] {
        let collector = Collector()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = collector
        guard parser.parse() else { throw SOAPError.malformedResponse }
        return collector.groups
    }

    private final class Collector: NSObject, XMLParserDelegate {
        var groups: [ZoneGroup] = []
        private var groupID = ""
        private var coordinator = ""
        private var members: [ZoneMember] = []
        private var satelliteDepth = 0

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if satelliteDepth > 0 {
                satelliteDepth += 1
                return
            }
            switch elementName {
            case "ZoneGroup":
                groupID = attributes["ID"] ?? ""
                coordinator = attributes["Coordinator"] ?? ""
                members = []
            case "ZoneGroupMember":
                guard attributes["Invisible"] != "1",
                      let uuid = attributes["UUID"],
                      let name = attributes["ZoneName"],
                      let host = attributes["Location"].flatMap(URL.init(string:))?.host()
                else { return }
                members.append(ZoneMember(uuid: uuid, roomName: name, host: host))
            case "Satellite":
                satelliteDepth = 1
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            if satelliteDepth > 0 {
                satelliteDepth -= 1
                return
            }
            if elementName == "ZoneGroup", !members.isEmpty {
                groups.append(ZoneGroup(id: groupID, coordinatorUUID: coordinator, members: members))
            }
        }
    }
}
