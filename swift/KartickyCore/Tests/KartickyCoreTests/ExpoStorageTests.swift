import Foundation
import Testing
@testable import KartickyCore

// Převzetí dat z Expo aplikace. Fixture `ExpoAsyncStorage/RCTAsyncLocalStorage_V1` je složka
// AsyncStorage, jak ji nechává `@react-native-async-storage` 2.x na iOS; data vyrobil TypeScript
// (`addCard`, `newGame`, `changeLife`, `changeCommanderDamage`): knihovna je delší než 1024 znaků,
// takže leží v souboru pojmenovaném MD5 klíče, testovací knihovna a hra jsou přímo v manifestu.

private func fixtureDirectory() throws -> URL {
    let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    return root.appending(path: "ExpoAsyncStorage/RCTAsyncLocalStorage_V1")
}

@Test func md5MatchesKnownValues() {
    #expect(md5Hex([]) == "d41d8cd98f00b204e9800998ecf8427e")
    #expect(md5Hex(Array("The quick brown fox jumps over the lazy dog".utf8)) == "9e107d9d372bb6826bd81d3542a419d6")
    #expect(ExpoStorage.fileName(forKey: "karticky-library-v1") == "fa13dd02209aad5c5e7ff92915a6217b")
    // Delší než jeden blok (64 bajtů) a s diakritikou.
    #expect(md5Hex(Array(String(repeating: "Kartičky ", count: 20).utf8)).count == 32)
}

@Test func readsInlineAndFileValues() throws {
    let values = ExpoStorage.values(
        for: ExpoStorage.libraryKeys + [ExpoStorage.gameKey, "missing-file", "not-there"], in: try fixtureDirectory()
    )
    #expect(values["karticky-library-v1"]?.hasPrefix("{\"version\":1") == true)
    #expect(values["karticky-dev-library-v1"]?.contains("Testovací karta") == true)
    #expect(values[ExpoStorage.gameKey] != nil)
    // V manifestu `null`, ale soubor chybí; klíč, který v manifestu není.
    #expect(values["missing-file"] == nil)
    #expect(values["not-there"] == nil)
}

@Test func readsLibraryAndGame() throws {
    let data = readExpoData(directories: [try fixtureDirectory()])
    let library = try #require(data.library)
    // Veřejná i testovací knihovna se spojí.
    #expect(Set(library.collection.map(\.key)) == ["elf1:nonfoil", "elf2:foil", "dev1:nonfoil"])
    #expect(library.collection.first { $0.key == "elf1:nonfoil" }?.quantity == 4)
    #expect(library.collection.first { $0.key == "elf2:foil" }?.card.lang == "it")
    #expect(library.wishlist.map(\.card.name) == ["Craterhoof Behemoth"])
    #expect(library.decks.map(\.name) == ["Elfové"])
    #expect(library.deleted?["c:old:nonfoil"] == "2026-11-10T10:00:00.000Z")

    let game = try #require(data.game)
    #expect(game.startingLife == 40 && game.commander)
    #expect(game.players.map(\.name) == ["Jakub", "Soupeř"])
    #expect(game.players[0].life == 28) // 40 − 7 − 5 (zranění od velitele ubírá i životy)
    #expect(game.players[0].commanderDamage[game.players[1].id] == 5)
}

@Test func missingOrBrokenStorageGivesNothing() throws {
    let temporary = FileManager.default.temporaryDirectory.appending(path: "expo-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temporary) }
    #expect(readExpoData(directories: [temporary]).isEmpty)

    try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    try Data("{nope".utf8).write(to: temporary.appending(path: "manifest.json"))
    #expect(readExpoData(directories: [temporary]).isEmpty)

    // Poškozená hodnota knihovny se přeskočí, hra se přečte.
    let manifest = #"{"karticky-library-v1":"{oops","karticky-life-game-v1":"{\"version\":2}"}"#
    try Data(manifest.utf8).write(to: temporary.appending(path: "manifest.json"))
    #expect(readExpoData(directories: [temporary]).isEmpty)
}

@Test func takeoverMergesAndNeverOverwrites() throws {
    let expo = try #require(readExpoData(directories: [try fixtureDirectory()]).library)
    var swift = emptyLibrary()
    // Ve Swift aplikaci už je jiná karta a stejná karta s jiným počtem.
    swift.collection = expo.collection.filter { $0.key == "elf1:nonfoil" }.map { entry in
        var entry = entry
        entry.quantity = 2
        return entry
    }
    let merged = takeOverExpoLibrary(swift, expo)
    #expect(Set(merged.collection.map(\.key)) == ["elf1:nonfoil", "elf2:foil", "dev1:nonfoil"])
    // U stejné karty platí Swift aplikace.
    #expect(merged.collection.first { $0.key == "elf1:nonfoil" }?.quantity == 2)
    #expect(merged.decks.count == 1 && merged.wishlist.count == 1)
    // Podruhé se nic nezmění.
    #expect(takeOverExpoLibrary(merged, expo) == merged)
}

@Test func directoriesStartWithApplicationSupport() {
    let dirs = ExpoStorage.directories(
        applicationSupport: URL(filePath: "/s"), documents: URL(filePath: "/d"), bundleIdentifier: "com.jakubcabalek.karticky"
    )
    #expect(dirs.first?.path(percentEncoded: false) == "/s/com.jakubcabalek.karticky/RCTAsyncLocalStorage_V1")
    #expect(dirs.count == 4)
}
