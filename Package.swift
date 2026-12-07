// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Kaskade",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Kaskade", path: "Sources/Kaskade")
    ],
    swiftLanguageModes: [.v5]
)
