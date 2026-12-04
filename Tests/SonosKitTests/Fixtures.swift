enum Fixtures {
    static let standaloneZoneGroupState = """
    <ZoneGroupState><ZoneGroups>\
    <ZoneGroup Coordinator="RINCON_38420BF7C4CC01400" ID="RINCON_38420BF7C4CC01400:1213975305">\
    <ZoneGroupMember UUID="RINCON_38420BF7C4CC01400" Location="http://192.168.1.19:1400/xml/device_description.xml" ZoneName="Séjour" Configuration="1" IdleState="1"/>\
    </ZoneGroup>\
    <ZoneGroup Coordinator="RINCON_000E58FDC66601400" ID="RINCON_38420BF7C4CC01400:1213975304">\
    <ZoneGroupMember UUID="RINCON_000E58FDC66601400" Location="http://192.168.1.16:1400/xml/device_description.xml" ZoneName="Bureau" Configuration="1" IdleState="1"/>\
    </ZoneGroup>\
    </ZoneGroups><VanishedDevices></VanishedDevices></ZoneGroupState>
    """

    static let groupedZoneGroupState = """
    <ZoneGroupState><ZoneGroups>\
    <ZoneGroup Coordinator="RINCON_AAA01400" ID="RINCON_AAA01400:1">\
    <ZoneGroupMember UUID="RINCON_AAA01400" Location="http://10.0.0.1:1400/xml/device_description.xml" ZoneName="Living"/>\
    <ZoneGroupMember UUID="RINCON_BBB01400" Location="http://10.0.0.2:1400/xml/device_description.xml" ZoneName="Kitchen"/>\
    </ZoneGroup>\
    </ZoneGroups></ZoneGroupState>
    """

    static let bondedZoneGroupState = """
    <ZoneGroupState><ZoneGroups>\
    <ZoneGroup Coordinator="RINCON_AAA01400" ID="RINCON_AAA01400:2">\
    <ZoneGroupMember UUID="RINCON_AAA01400" Location="http://10.0.0.1:1400/xml/device_description.xml" ZoneName="Living" Configuration="1">\
    <Satellite UUID="RINCON_SAT01400" Location="http://10.0.0.8:1400/xml/device_description.xml" ZoneName="Living" Invisible="1" ChannelMapSet="RINCON_AAA01400:LF,RF;RINCON_SAT01400:SW"/>\
    </ZoneGroupMember>\
    <ZoneGroupMember UUID="RINCON_SUB01400" Location="http://10.0.0.9:1400/xml/device_description.xml" ZoneName="Living" Invisible="1"/>\
    </ZoneGroup>\
    </ZoneGroups></ZoneGroupState>
    """

    static func soapResponse(action: String, service: String, body: String) -> String {
        """
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">\
        <s:Body><u:\(action)Response xmlns:u="\(service)">\(body)</u:\(action)Response></s:Body></s:Envelope>
        """
    }

    static let upnpFault = """
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">\
    <s:Body><s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring><detail>\
    <UPnPError xmlns="urn:schemas-upnp-org:control-1-0"><errorCode>701</errorCode><errorDescription>ERROR_AV_UPNP_AVT_INVALID_TRANSITION</errorDescription></UPnPError>\
    </detail></s:Fault></s:Body></s:Envelope>
    """

    static func escapeXML(_ xml: String) -> String {
        xml
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static let getVolumeResponse = """
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:GetVolumeResponse xmlns:u="urn:schemas-upnp-org:service:RenderingControl:1"><CurrentVolume>29</CurrentVolume></u:GetVolumeResponse></s:Body></s:Envelope>
    """

    static let getMuteResponse = """
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:GetMuteResponse xmlns:u="urn:schemas-upnp-org:service:RenderingControl:1"><CurrentMute>0</CurrentMute></u:GetMuteResponse></s:Body></s:Envelope>
    """

    static let getGroupVolumeResponse = """
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:GetGroupVolumeResponse xmlns:u="urn:schemas-upnp-org:service:GroupRenderingControl:1"><CurrentVolume>13</CurrentVolume></u:GetGroupVolumeResponse></s:Body></s:Envelope>
    """

    static let getGroupMuteResponse = """
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:GetGroupMuteResponse xmlns:u="urn:schemas-upnp-org:service:GroupRenderingControl:1"><CurrentMute>0</CurrentMute></u:GetGroupMuteResponse></s:Body></s:Envelope>
    """

    static let getTransportInfoStopped = """
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:GetTransportInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"><CurrentTransportState>STOPPED</CurrentTransportState><CurrentTransportStatus>OK</CurrentTransportStatus><CurrentSpeed>1</CurrentSpeed></u:GetTransportInfoResponse></s:Body></s:Envelope>
    """

    static let groupedZoneGroupStateOfRealRooms = """
    <ZoneGroupState><ZoneGroups>\
    <ZoneGroup Coordinator="RINCON_38420BF7C4CC01400" ID="RINCON_38420BF7C4CC01400:1213975306">\
    <ZoneGroupMember UUID="RINCON_38420BF7C4CC01400" Location="http://192.168.1.19:1400/xml/device_description.xml" ZoneName="Séjour" Configuration="1"/>\
    <ZoneGroupMember UUID="RINCON_000E58FDC66601400" Location="http://192.168.1.16:1400/xml/device_description.xml" ZoneName="Bureau" Configuration="1"/>\
    </ZoneGroup>\
    </ZoneGroups></ZoneGroupState>
    """
}
