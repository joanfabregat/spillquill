// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "measure",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(path: "../../ParakeetCore")],
    targets: [
        // The model on its own, for any length and kind of processor.
        .executableTarget(name: "measure"),
        // The engine, used as the apps do.
        .executableTarget(name: "engine", dependencies: ["ParakeetCore"]),
    ]
)
