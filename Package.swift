// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudeUsageTouchBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ClaudeUsageTouchBar", targets: ["ClaudeUsageTouchBar"]),
        .library(name: "ClaudeUsageCore", targets: ["ClaudeUsageCore"]),
    ],
    targets: [
        .target(name: "ClaudeUsageCore"),
        .executableTarget(
            name: "ClaudeUsageTouchBar",
            dependencies: ["ClaudeUsageCore"],
            resources: [.copy("Resources/Info.plist")]
        ),
        .testTarget(name: "ClaudeUsageCoreTests", dependencies: ["ClaudeUsageCore"]),
    ]
)
