// swift-tools-version: 6.0
import PackageDescription

// Srovnávací test enginu proti Forge: naše strana (souboje 1 na 1 a export balíčků do .dck).
// Forge sám se spouští mimo repozitář (viz README). Do aplikace ani na web nepatří.
let package = Package(
    name: "ForgeBench",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../swift/KartickyCore")],
    targets: [
        .executableTarget(
            name: "forge-bench",
            dependencies: [.product(name: "KartickyCore", package: "KartickyCore")],
            path: "Sources/ForgeBench"
        ),
    ],
    swiftLanguageModes: [.v5]
)
