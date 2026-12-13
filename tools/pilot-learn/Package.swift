// swift-tools-version: 6.0
import PackageDescription

// Učení pilota neuronkou ze hry sama se sebou: příkazová řádka nad enginem z KartickyCore (běží na Macu).
// Do aplikace ani na web nepatří. Návod: README.md.
let package = Package(
    name: "PilotLearn",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../swift/KartickyCore")],
    targets: [
        .executableTarget(
            name: "pilot-learn",
            dependencies: [.product(name: "KartickyCore", package: "KartickyCore")],
            path: "Sources/PilotLearn"
        ),
    ],
    swiftLanguageModes: [.v5]
)
