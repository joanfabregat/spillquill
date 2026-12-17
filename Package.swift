// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SpillQuill",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SpillQuillCore", targets: ["SpillQuillCore"]),
    ],
    traits: [
        // The Mac App Store edition is built without it. `#if FullEdition` in the code follows it, mostly in
        // App/Edition.swift.
        .trait(name: "FullEdition", description: "Types into other apps, and updates itself."),
        .default(enabledTraits: ["FullEdition"]),
    ],
    dependencies: [
        // Runs Parakeet. Without traits, its text-to-speech and speaker recognition are left out.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: []),
        // Installs updates. Only Update/SparkleUpdater.swift uses it.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        .target(name: "SpillQuillCore"),
        .executableTarget(
            name: "SpillQuillMac",
            dependencies: [
                "SpillQuillCore", .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "Sparkle", package: "Sparkle", condition: .when(traits: ["FullEdition"])),
            ]
        ),
        .testTarget(name: "SpillQuillCoreTests", dependencies: ["SpillQuillCore"]),
        .testTarget(name: "SpillQuillMacTests", dependencies: ["SpillQuillMac", "SpillQuillCore"]),
    ]
)
