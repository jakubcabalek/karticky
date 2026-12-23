// swift-tools-version: 6.0
import PackageDescription

// Měření rozpoznání fotky stolu („Spočítat boj“) na syntetických scénách z make_scenes.py.
// Běží jen na Macu (Vision). Čtení stolu je tentýž kód jako v aplikaci: symlinky na
// swift/Karticky/Services/Scanner/TablePhotoReader.swift a CardImageReader.swift.
let package = Package(
    name: "TableBench",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../swift/KartickyCore")],
    targets: [
        .executableTarget(
            name: "TableBench",
            dependencies: [.product(name: "KartickyCore", package: "KartickyCore")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
