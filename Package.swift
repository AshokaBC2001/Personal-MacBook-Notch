// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PersonalNotch",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "PersonalNotch",
            path: "Sources/PersonalNotch",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
