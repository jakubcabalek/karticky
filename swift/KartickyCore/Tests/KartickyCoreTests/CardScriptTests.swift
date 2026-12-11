import Foundation
import Testing
@testable import KartickyCore

/// Složka se skripty karet ve zdrojích (testy čtou přímo soubory, aby chyba v JSONu neprošla potichu).
private let scriptFolder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/KartickyCore/Resources/CardScripts")

private let knownPrintings: [String: CardPrinting] = {
    var all: [String: CardPrinting] = [:]
    for deck in OpponentDecks.all + OpponentDecks.duel {
        for entry in deck.deck.commander + deck.deck.main { all[entry.card.name] = entry.card }
    }
    for card in OpponentDecks.upgradeCards { all[card.name] = card }
    return all
}()

@Test func cardScriptFilesAreValidJSON() throws {
    let files = try FileManager.default.contentsOfDirectory(at: scriptFolder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
    #expect(!files.isEmpty)
    for file in files {
        let data = try Data(contentsOf: file)
        #expect(throws: Never.self, "\(file.lastPathComponent)") {
            _ = try JSONDecoder().decode([String: [String: [String]]].self, from: data)
        }
    }
    #expect(CardScripts.lines["Vivid Creek"] != nil)
}

/// Každá přepsaná věta se teď přečte a karta, kterou engine zná, ji opravdu má.
@Test func cardScriptsAreRead() {
    var checked = 0
    for (name, sentences) in CardScripts.lines {
        guard let printing = knownPrintings[name] else { continue }
        let card = EngineCard(printing)
        for sentence in sentences.keys {
            #expect(!card.unread.contains(sentence), "\(name): „\(sentence)“ se pořád nečte")
            checked += 1
        }
        // Překlep v klíči: věta, kterou karta nemá, by se tiše ignorovala. Bez skriptu musí být nepřečtená.
        let original = EngineCard(printing, scripts: false)
        for sentence in sentences.keys {
            #expect(original.unread.contains(sentence), "\(name): věta „\(sentence)“ v kartě není (nebo ji engine čte i bez skriptu)")
        }
    }
    #expect(checked > 0)
}
