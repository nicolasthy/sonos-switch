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
            case "probe":
                guard arguments.count == 2 else {
                    print("usage: spike spotify probe <room>")
                    return
                }
                try await SpotifyProbe.run(room: arguments[1], api: SpotifyAPI(auth: makeAuth()))
            default:
                print("usage: spike spotify login | whoami | logout | devices | player | probe <room>")
            }
        } catch SpotifyError.notSignedIn {
            fail("not signed in, run: spike spotify login")
        } catch {
            fail("spotify failed: \(error)")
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
