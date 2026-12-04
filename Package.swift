// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SonosSwitch",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "SonosKit", targets: ["SonosKit"]),
        .library(name: "SpotifyKit", targets: ["SpotifyKit"]),
        .library(name: "Router", targets: ["Router"]),
        .executable(name: "SonosSwitch", targets: ["SonosSwitch"]),
        .executable(name: "spike", targets: ["spike"]),
    ],
    targets: [
        .target(name: "SonosKit"),
        .target(name: "SpotifyKit"),
        .target(name: "Router"),
        .executableTarget(name: "SonosSwitch"),
        .executableTarget(name: "spike", dependencies: ["SonosKit", "SpotifyKit"]),
        .testTarget(name: "SonosKitTests", dependencies: ["SonosKit"]),
        .testTarget(name: "SpotifyKitTests", dependencies: ["SpotifyKit"]),
        .testTarget(name: "RouterTests", dependencies: ["Router"]),
    ],
    swiftLanguageModes: [.v6]
)
