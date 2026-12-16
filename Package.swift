// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Yapparrot",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "YapparrotCore", targets: ["YapparrotCore"]),
    ],
    targets: [
        .target(name: "YapparrotCore"),
        .executableTarget(name: "YapparrotMac", dependencies: ["YapparrotCore"]),
        .testTarget(name: "YapparrotCoreTests", dependencies: ["YapparrotCore"]),
        .testTarget(name: "YapparrotMacTests", dependencies: ["YapparrotMac", "YapparrotCore"]),
    ]
)
