// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Awwthenticator",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AuthCore"),
        .executableTarget(name: "Awwthenticator", dependencies: ["AuthCore"]),
        .testTarget(name: "AuthCoreTests", dependencies: ["AuthCore"]),
    ]
)
