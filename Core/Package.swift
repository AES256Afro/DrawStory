// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DrawStoryCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "DrawStoryCore", targets: ["DrawStoryCore"])
    ],
    targets: [
        .target(name: "DrawStoryCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "DrawStoryCoreTests", dependencies: ["DrawStoryCore"], swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
