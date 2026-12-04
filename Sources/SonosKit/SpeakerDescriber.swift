import Foundation

public protocol SpeakerDescriber: Sendable {
    func describe(host: String) async throws -> SonosSpeaker
}

public struct HTTPSpeakerDescriber: SpeakerDescriber {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func describe(host: String) async throws -> SonosSpeaker {
        var request = URLRequest(url: URL(string: "http://\(host):1400/xml/device_description.xml")!)
        request.timeoutInterval = 3
        let (data, _) = try await session.data(for: request)
        let description = try DeviceDescriptionParser.parse(data)
        return SonosSpeaker(roomName: description.roomName, uuid: description.uuid, host: host, modelName: description.modelName)
    }
}
