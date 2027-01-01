// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BuilderOS",
    platforms: [.macOS(.v14)],
    targets: [
        // Models, API client and the derived views (needs-you, progress). No UI.
        .target(name: "BuilderCore"),
        .executableTarget(name: "BuilderOS", dependencies: ["BuilderCore"]),
        .testTarget(name: "BuilderCoreTests", dependencies: ["BuilderCore"]),
    ]
)
