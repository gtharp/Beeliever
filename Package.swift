// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Beeliever",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Beeliever",
            path: "Sources/Beeliever",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "BeelieverTests",
            dependencies: ["Beeliever"],
            path: "Tests/BeelieverTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
