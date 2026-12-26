// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "passpass",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PassPassCore"),
        .executableTarget(name: "passpass", dependencies: ["PassPassCore"]),
        .testTarget(name: "PassPassCoreTests", dependencies: ["PassPassCore"]),
    ]
)
