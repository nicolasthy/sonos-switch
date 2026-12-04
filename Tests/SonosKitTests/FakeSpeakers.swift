import Foundation
import Synchronization
@testable import SonosKit

final class FakeSpeakers: Sendable {
    struct Room: Sendable {
        var volume: Int
        var muted = false
        var transport = "STOPPED"
        var groupVolume: Int
        var groupMuted = false
        var failing = false

        init(volume: Int) {
            self.volume = volume
            self.groupVolume = volume
        }
    }

    private struct State {
        var rooms: [String: Room]
        var topology: String
        var requests: [String] = []
        var inFlight = 0
        var maxInFlight = 0
    }

    private let state: Mutex<State>
    private let delay: Duration

    init(rooms: [String: Room], topology: String = Fixtures.standaloneZoneGroupState, delay: Duration = .zero) {
        state = Mutex(State(rooms: rooms, topology: topology))
        self.delay = delay
    }

    var requests: [String] { state.withLock { $0.requests } }
    var maxInFlight: Int { state.withLock { $0.maxInFlight } }

    func update(host: String, _ change: (inout Room) -> Void) {
        state.withLock { change(&$0.rooms[host]!) }
    }

    func setTopology(_ xml: String) {
        state.withLock { $0.topology = xml }
    }

    func makeClient() -> SOAPClient {
        SOAPClient { [self] request in try await handle(request) }
    }

    private func handle(_ request: URLRequest) async throws -> (Data, Int) {
        let host = request.url?.host() ?? ""
        let header = request.value(forHTTPHeaderField: "SOAPACTION") ?? ""
        let action = header.split(separator: "#").last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) } ?? ""

        state.withLock { state in
            state.requests.append("\(host) \(action)")
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
        }
        defer { state.withLock { $0.inFlight -= 1 } }
        if delay > .zero { try await Task.sleep(for: delay) }

        let snapshot = state.withLock { $0 }
        if action == "GetZoneGroupState" {
            let body = "<ZoneGroupState>\(Fixtures.escapeXML(snapshot.topology))</ZoneGroupState>"
            return (response(action, .zoneGroupTopology, body), 200)
        }
        guard let room = snapshot.rooms[host], !room.failing else { return (Data(), 500) }

        switch action {
        case "GetVolume": return (response(action, .renderingControl, "<CurrentVolume>\(room.volume)</CurrentVolume>"), 200)
        case "GetMute": return (response(action, .renderingControl, "<CurrentMute>\(room.muted ? 1 : 0)</CurrentMute>"), 200)
        case "GetTransportInfo": return (response(action, .avTransport, "<CurrentTransportState>\(room.transport)</CurrentTransportState>"), 200)
        case "GetGroupVolume": return (response(action, .groupRenderingControl, "<CurrentVolume>\(room.groupVolume)</CurrentVolume>"), 200)
        case "GetGroupMute": return (response(action, .groupRenderingControl, "<CurrentMute>\(room.groupMuted ? 1 : 0)</CurrentMute>"), 200)
        case "SetVolume":
            let value = Self.argument("DesiredVolume", in: request).flatMap { Int($0) } ?? 0
            update(host: host) { $0.volume = value }
            return (response(action, .renderingControl, ""), 200)
        case "SetMute":
            let value = Self.argument("DesiredMute", in: request) == "1"
            update(host: host) { $0.muted = value }
            return (response(action, .renderingControl, ""), 200)
        default: return (Data(), 500)
        }
    }

    private static func argument(_ name: String, in request: URLRequest) -> String? {
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        guard let open = body.range(of: "<\(name)>"), let close = body.range(of: "</\(name)>") else { return nil }
        return String(body[open.upperBound..<close.lowerBound])
    }

    private func response(_ action: String, _ service: SonosService, _ body: String) -> Data {
        Data(Fixtures.soapResponse(action: action, service: service.urn, body: body).utf8)
    }
}
