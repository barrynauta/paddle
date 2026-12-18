// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "paddle",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "paddle", path: "Sources/paddle"),
        .testTarget(name: "PaddleTests", dependencies: ["paddle"], path: "Tests/PaddleTests"),
    ]
)
