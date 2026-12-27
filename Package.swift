// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tare",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "TareCore"),
        .executableTarget(name: "Tare", dependencies: ["TareCore"]),
        .testTarget(name: "TareCoreTests", dependencies: ["TareCore"], resources: [.copy("Fixtures")]),
    ]
)
