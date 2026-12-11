// swift-tools-version: 6.0
import PackageDescription

// Trénink pilota: příkazová řádka nad enginem z KartickyCore. Spouští ji `server.mjs` (lokální webové rozhraní).
// Do aplikace ani na web nepatří.
let package = Package(
    name: "PilotTrainer",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../swift/KartickyCore")],
    targets: [
        .executableTarget(
            name: "pilot-trainer-engine",
            dependencies: [.product(name: "KartickyCore", package: "KartickyCore")],
            path: "Sources/Engine"
        ),
    ],
    swiftLanguageModes: [.v5]
)
