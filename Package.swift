// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "NfsT",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "NfsT"),
        .testTarget(name: "NfsTTests", dependencies: ["NfsT"]),
    ]
)
