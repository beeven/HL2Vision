// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HL2VisionInstaller",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "HL2VisionInstaller",
            path: "Sources/HL2VisionInstaller"
        )
    ]
)
