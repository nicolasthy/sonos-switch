import Foundation

public struct TransferResponse: Sendable, Equatable {
    public let status: Int
    public let reason: String?
    public let message: String?

    public init(status: Int, body: Data) {
        let detail = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error
        self.status = status
        reason = detail?.reason
        message = detail?.message
    }

    public var outcome: TransferOutcome {
        switch status {
        case 200...299:
            .accepted
        case 403 where reason == "PREMIUM_REQUIRED":
            .premiumRequired
        case 403 where message?.localizedCaseInsensitiveContains("restrict") == true:
            .restricted
        case 404 where reason == "NO_ACTIVE_DEVICE":
            .noActiveDevice
        case 404:
            .deviceNotFound
        default:
            .other
        }
    }

    private struct ErrorBody: Decodable {
        let error: Detail

        struct Detail: Decodable {
            let reason: String?
            let message: String?
        }
    }
}

public enum TransferOutcome: Sendable, Equatable {
    case accepted
    case deviceNotFound
    case restricted
    case noActiveDevice
    case premiumRequired
    case other

    public var verdict: String {
        switch self {
        case .accepted: "accepted: Spotify can target this device"
        case .deviceNotFound: "device not found: Spotify does not know this id"
        case .restricted: "restricted: Spotify refuses Web API control of this device"
        case .noActiveDevice: "no active device"
        case .premiumRequired: "Premium required"
        case .other: "unclassified failure"
        }
    }
}
