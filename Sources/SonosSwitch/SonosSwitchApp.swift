import SwiftUI

@main
struct SonosSwitchApp: App {
    var body: some Scene {
        MenuBarExtra("Sonos Switch", systemImage: "hifispeaker") {
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
