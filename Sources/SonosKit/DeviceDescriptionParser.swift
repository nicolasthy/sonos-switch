import Foundation

public struct DeviceDescription: Sendable, Equatable {
    public let roomName: String
    public let uuid: String
    public let modelName: String
}

public enum DeviceDescriptionError: Error, Equatable {
    case malformed
    case missingField(String)
}

public enum DeviceDescriptionParser {
    private static let fields: Set<String> = ["roomName", "UDN", "modelName"]

    public static func parse(_ data: Data) throws -> DeviceDescription {
        let collector = Collector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        guard parser.parse() || collector.isComplete else { throw DeviceDescriptionError.malformed }

        func value(_ key: String) throws -> String {
            guard let text = collector.values[key], !text.isEmpty else {
                throw DeviceDescriptionError.missingField(key)
            }
            return text
        }

        let udn = try value("UDN")
        let uuid = udn.hasPrefix("uuid:") ? String(udn.dropFirst(5)) : udn
        return DeviceDescription(roomName: try value("roomName"), uuid: uuid, modelName: try value("modelName"))
    }

    private final class Collector: NSObject, XMLParserDelegate {
        var values: [String: String] = [:]
        private var current: String?
        private var buffer = ""

        var isComplete: Bool { values.count == DeviceDescriptionParser.fields.count }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            guard DeviceDescriptionParser.fields.contains(elementName), values[elementName] == nil else { return }
            current = elementName
            buffer = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if current != nil { buffer += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            guard current == elementName else { return }
            values[elementName] = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            current = nil
            if isComplete { parser.abortParsing() }
        }
    }
}
