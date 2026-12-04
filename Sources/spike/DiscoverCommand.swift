import Foundation
import SonosKit

enum DiscoverCommand {
    static func run(arguments: [String]) async {
        let seconds = arguments.firstIndex(of: "--timeout").flatMap { Int(arguments[safe: $0 + 1] ?? "") } ?? 5
        let bonjour = BonjourHostSource(timeout: .seconds(seconds))
        let ssdp = SSDPHostSource(timeout: .seconds(seconds))
        let sources: [any HostSource] = switch arguments.firstIndex(of: "--source").flatMap({ arguments[safe: $0 + 1] }) {
        case "bonjour": [bonjour]
        case "ssdp": [ssdp]
        default: [bonjour, ssdp]
        }
        let discovery = SonosDiscovery(sources: sources)

        let clock = ContinuousClock()
        let start = clock.now
        var first: Duration?
        var last: Duration?
        var count = 0

        for await speaker in discovery.speakers() {
            let elapsed = clock.now - start
            first = first ?? elapsed
            last = elapsed
            count += 1
            print("+\(format(elapsed))  \(speaker.roomName)  \(speaker.uuid)  \(speaker.host)  \(speaker.modelName)")
        }

        guard let first, let last else {
            print("no speakers found in \(seconds)s")
            return
        }
        print("\(count) speakers, first at \(format(first)), last at \(format(last))")
    }

    private static func format(_ duration: Duration) -> String {
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        return String(format: "%.3fs", seconds)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
