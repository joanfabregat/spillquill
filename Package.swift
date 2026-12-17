// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SpillQuill",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SpillQuillCore", targets: ["SpillQuillCore"]),
    ],
    dependencies: [
        // Runs Parakeet. Without traits, its text-to-speech and speaker recognition are left out.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: []),
    ],
    targets: [
        .target(name: "SpillQuillCore"),
        .executableTarget(
            name: "SpillQuillMac",
            dependencies: ["SpillQuillCore", .product(name: "FluidAudio", package: "FluidAudio")]
        ),
        .testTarget(name: "SpillQuillCoreTests", dependencies: ["SpillQuillCore"]),
        .testTarget(name: "SpillQuillMacTests", dependencies: ["SpillQuillMac", "SpillQuillCore"]),
    ]
)
