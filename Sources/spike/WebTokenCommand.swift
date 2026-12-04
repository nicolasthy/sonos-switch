import Foundation
import SpotifyKit

enum WebTokenCommand {
    static let notice = "notice: the private Spotify route is unsupported and against Spotify's developer terms, it may break or be blocked without notice"

    static func run(arguments: [String]) throws {
        let provider = KeychainWebTokenProvider()
        switch arguments.first {
        case "set":
            try set(provider)
        case "status":
            if let token = try provider.load() {
                print("configured (\(token.characterCount) chars)")
            } else {
                print("not configured")
            }
        case "clear":
            try provider.clear()
            print("cleared")
        default:
            print("usage: spike spotify web-token set | status | clear")
            print(notice)
        }
    }

    private static func set(_ provider: KeychainWebTokenProvider) throws {
        print(notice)
        guard isatty(STDIN_FILENO) == 1 else {
            print("stdin is not a terminal, run this in an interactive shell so the token is not echoed")
            exit(1)
        }
        print("paste the web-player token (authorization header value, with or without 'Bearer '), then press return. Input is hidden:")
        guard let line = readHiddenLine() else {
            print("no input")
            exit(1)
        }
        do {
            let token = try ConnectToken(pasted: line)
            try provider.save(token)
            print("saved (\(token.characterCount) chars)")
        } catch let error as ConnectTokenError {
            print("rejected: \(error)")
            exit(1)
        }
    }

    private static func readHiddenLine() -> String? {
        var original = termios()
        guard tcgetattr(STDIN_FILENO, &original) == 0 else { return nil }
        var silent = original
        silent.c_lflag &= ~tcflag_t(ECHO)
        guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &silent) == 0 else { return nil }
        defer {
            tcsetattr(STDIN_FILENO, TCSAFLUSH, &original)
            print("")
        }
        return readLine(strippingNewline: true)
    }
}
