import Foundation

public enum SOAPError: Error, Equatable {
    case fault(code: String, description: String?)
    case httpStatus(Int)
    case malformedResponse
}

enum SOAPEnvelope {
    static func request(service: SonosService, action: String, arguments: [(name: String, value: String)]) -> Data {
        let body = arguments.map { "<\($0.name)>\(escape($0.value))</\($0.name)>" }.joined()
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>\
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">\
        <s:Body><u:\(action) xmlns:u="\(service.urn)">\(body)</u:\(action)></s:Body></s:Envelope>
        """
        return Data(xml.utf8)
    }

    static func soapAction(service: SonosService, action: String) -> String {
        "\"\(service.urn)#\(action)\""
    }

    static func parseResponse(_ data: Data, status: Int) throws -> [String: String] {
        let collector = LeafCollector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        let parsed = parser.parse()

        if let code = collector.leaves["errorCode"] {
            throw SOAPError.fault(code: code, description: collector.leaves["errorDescription"])
        }
        guard (200..<300).contains(status) else { throw SOAPError.httpStatus(status) }
        guard parsed else { throw SOAPError.malformedResponse }
        return collector.leaves
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private final class LeafCollector: NSObject, XMLParserDelegate {
        struct Frame {
            let name: String
            var text = ""
            var hasChildren = false
        }

        var leaves: [String: String] = [:]
        private var stack: [Frame] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if !stack.isEmpty { stack[stack.count - 1].hasChildren = true }
            stack.append(Frame(name: elementName.split(separator: ":").last.map(String.init) ?? elementName))
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if !stack.isEmpty { stack[stack.count - 1].text += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            guard let frame = stack.popLast() else { return }
            if !frame.hasChildren { leaves[frame.name] = frame.text }
        }
    }
}
