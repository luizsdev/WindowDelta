// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "WindowDelta",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "WindowDelta", targets: ["WindowDelta"]),
    .library(name: "WindowDeltaBlood", targets: ["WindowDeltaBlood"]),
    .executable(name: "windowdelta", targets: ["WindowDeltaCLI"]),
  ],
  targets: [
    .target(
      name: "WindowDelta", path: "Sources",
      resources: [.copy("Resources/libWindowDeltaKernel.dylib")]),
    .binaryTarget(name: "CWindowDelta", path: "Vendor/CWindowDelta.xcframework"),
    .target(
      name: "WindowDeltaBlood", dependencies: ["WindowDelta", "CWindowDelta"], path: "Blood"),
    .executableTarget(name: "WindowDeltaCLI", dependencies: ["WindowDelta"], path: "Examples"),
  ],
  swiftLanguageModes: [.v6]
)
