// swift-tools-version: 6.2
import PackageDescription

// Parakeet for the iPhone and iPad app only. The keyboard never links it: iOS gives keyboards far too little memory
// for the model. A package of its own, so that FluidAudio is built without its traits, as on the Mac.
let package = Package(
    name: "ParakeetKit",
    platforms: [.iOS(.v18)],
    products: [.library(name: "ParakeetKit", targets: ["ParakeetKit"])],
    dependencies: [
        // The same version as the Mac app. Without traits, its text-to-speech and speaker recognition are left out.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: []),
    ],
    targets: [
        .target(name: "ParakeetKit", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
    ]
)
