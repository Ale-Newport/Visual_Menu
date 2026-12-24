// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MenuCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "MenuCore", targets: ["MenuCore"]),
    ],
    targets: [
        .target(
            name: "MenuCore",
            resources: [.process("Resources")],
            swiftSettings: [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]
        ),
        .testTarget(name: "MenuCoreTests", dependencies: ["MenuCore"], resources: [.copy("Fixtures")]),
    ]
)
