// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WindowDelta",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "WindowDelta", targets: ["WindowDelta"]),
        .executable(name: "windowdelta", targets: ["WindowDeltaCLI"]),
    ],
    targets: [
        .binaryTarget(name: "CWindowDelta", path: "Vendor/CWindowDelta.xcframework"),
        .target(name: "WindowDelta", dependencies: ["CWindowDelta"], path: "Sources"),
        .executableTarget(name: "WindowDeltaCLI", dependencies: ["WindowDelta"], path: "Examples"),
    ],
    swiftLanguageModes: [.v5]
)
