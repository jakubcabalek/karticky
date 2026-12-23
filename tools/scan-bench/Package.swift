// swift-tools-version: 6.0
import Foundation
import PackageDescription

// Měření živého skeneru na syntetických snímcích z make_frames.py. Běží jen na Macu (Vision).
// Čtení je tentýž kód jako v aplikaci (symlink na CardImageReader.swift). Srovnání s předchozí verzí:
// SCAN_BENCH_OLD_CORE=<cesta k swift/KartickyCore ze staršího commitu> přepne na původní postup (Old.swift).
let oldCore = ProcessInfo.processInfo.environment["SCAN_BENCH_OLD_CORE"]
let package = Package(
    name: "ScanBench",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "KartickyCore", path: oldCore ?? "../../swift/KartickyCore")],
    targets: [
        .executableTarget(
            name: "ScanBench",
            dependencies: [.product(name: "KartickyCore", package: "KartickyCore")],
            exclude: oldCore == nil ? ["Old.swift"] : ["CardImageReader.swift", "New.swift"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
