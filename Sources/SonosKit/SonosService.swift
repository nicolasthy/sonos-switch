public enum SonosService: Sendable, CaseIterable {
    case zoneGroupTopology
    case avTransport
    case renderingControl
    case groupRenderingControl
    case contentDirectory
    case musicServices

    public var controlPath: String {
        switch self {
        case .zoneGroupTopology: "/ZoneGroupTopology/Control"
        case .avTransport: "/MediaRenderer/AVTransport/Control"
        case .renderingControl: "/MediaRenderer/RenderingControl/Control"
        case .groupRenderingControl: "/MediaRenderer/GroupRenderingControl/Control"
        case .contentDirectory: "/MediaServer/ContentDirectory/Control"
        case .musicServices: "/MusicServices/Control"
        }
    }

    public var urn: String {
        switch self {
        case .zoneGroupTopology: "urn:schemas-upnp-org:service:ZoneGroupTopology:1"
        case .avTransport: "urn:schemas-upnp-org:service:AVTransport:1"
        case .renderingControl: "urn:schemas-upnp-org:service:RenderingControl:1"
        case .groupRenderingControl: "urn:schemas-upnp-org:service:GroupRenderingControl:1"
        case .contentDirectory: "urn:schemas-upnp-org:service:ContentDirectory:1"
        case .musicServices: "urn:schemas-upnp-org:service:MusicServices:1"
        }
    }
}
