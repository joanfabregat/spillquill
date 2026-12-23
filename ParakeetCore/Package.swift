// swift-tools-version: 6.2
import PackageDescription

// Runs the Parakeet speech model on Core ML, for the Mac app and the iPhone and iPad app. Uses nothing but Apple's
// frameworks.
let package = Package(
    name: "ParakeetCore",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "ParakeetCore", targets: ["ParakeetCore"])],
    targets: [
        .target(name: "ParakeetCore"),
        .testTarget(name: "ParakeetCoreTests", dependencies: ["ParakeetCore"]),
    ]
)
