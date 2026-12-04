import Foundation
import SpotifyKit

enum SpotifyCommand {
    static func run(arguments: [String]) async {
        do {
            switch arguments.first {
            case "login":
                try await login()
            case "whoami":
                try await whoami()
            case "logout":
                try await makeAuth().signOut()
                print("signed out")
            case "expire":
                try await makeAuth().expireAccessToken()
                print("access token marked expired, refresh token kept")
            case "devices":
                try await SpotifyDevicesOutput.devices(api: SpotifyAPI(auth: makeAuth()))
            case "player":
                try await SpotifyDevicesOutput.player(api: SpotifyAPI(auth: makeAuth()))
            case "mac":
                try await macPlayback(arguments: Array(arguments.dropFirst()))
            case "verify-active":
                try await VerifyActiveCommand.run(arguments: Array(arguments.dropFirst()), api: SpotifyAPI(auth: makeAuth()))
            case "web-token":
                try WebTokenCommand.run(arguments: Array(arguments.dropFirst()))
            case "probe":
                guard arguments.count == 2 else {
                    print("usage: spike spotify probe <room>")
                    return
                }
                try await SpotifyProbe.run(room: arguments[1], api: SpotifyAPI(auth: makeAuth()))
            default:
                print("usage: spike spotify login | whoami | logout | devices | player | web-token set|status|clear | probe <room> | mac play <context uri> | mac pause")
            }
        } catch SpotifyError.notSignedIn {
            fail("not signed in, run: spike spotify login")
        } catch {
            fail("spotify failed: \(error)")
        }
    }

    static func fallback(arguments: [String]) async {
        do {
            try await FallbackCommand.run(arguments: arguments, api: SpotifyAPI(auth: makeAuth()))
        } catch SpotifyError.notSignedIn {
            fail("not signed in, run: spike spotify login")
        } catch let error as SpotifyHandoffError {
            fail(error.message)
        } catch {
            fail("fallback failed: \(error)")
        }
    }

    private static func macPlayback(arguments: [String]) async throws {
        let api = SpotifyAPI(auth: try makeAuth())
        let macs = try await api.devices().filter { $0.type == "Computer" && $0.name == Host.current().localizedName }
        guard let mac = macs.first else {
            fail("this Mac is not a Spotify device, open Spotify.app")
        }
        switch arguments.first {
        case "play" where arguments.count == 2:
            try await api.play(on: mac.id, contextURI: arguments[1])
            print("playing \(arguments[1]) on \(mac.name)")
        case "pause":
            try await api.pause(on: mac.id)
            print("paused \(mac.name)")
        default:
            print("usage: spike spotify mac play <context uri> | mac pause")
        }
    }

    private static func makeAuth() throws -> SpotifyAuth {
        SpotifyAuth(config: try SpotifyConfig.load(), store: KeychainTokenStore())
    }

    private static func login() async throws {
        let config = try SpotifyConfig.load()
        let auth = SpotifyAuth(config: config, store: KeychainTokenStore())
        let pkce = PKCE.generate()
        var generator = SystemRandomNumberGenerator()
        let state = PKCE.randomString(length: 32, using: &generator)
        let server = LoopbackCallbackServer(port: config.redirectPort, expectedState: state)
        _ = try await server.start()

        let url = SpotifyOAuth.authorizeURL(
            clientID: config.clientID,
            redirectURI: config.redirectURI,
            challenge: pkce.challenge,
            state: state
        )
        print("open this URL to sign in:\n\(url.absoluteString)")
        if ProcessInfo.processInfo.environment["SONOS_SWITCH_NO_OPEN"] == nil {
            openInBrowser(url)
        }
        print("waiting for the browser callback on \(config.redirectURI) …")
        fflush(stdout)

        let code = try await server.awaitCode()
        try await auth.signIn(code: code, verifier: pkce.verifier)
        let profile = try await SpotifyProfile.fetch(accessToken: try await auth.validAccessToken())
        print("signed in as \(profile.label) (\(profile.id))")
    }

    private static func whoami() async throws {
        let auth = try makeAuth()
        let profile = try await SpotifyProfile.fetch(accessToken: try await auth.validAccessToken())
        print("name: \(profile.label)")
        print("id: \(profile.id)")
        print("product: \(profile.product ?? "unknown")")
        print("refreshed: \(await auth.refreshCount > 0 ? "yes" : "no")")
    }

    private static func openInBrowser(_ url: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = [url.absoluteString]
        try? process.run()
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
