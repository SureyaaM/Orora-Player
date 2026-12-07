// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Orora",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "Orora",
            path: "Sources/OroraPlayer"
        )
    ]
)
