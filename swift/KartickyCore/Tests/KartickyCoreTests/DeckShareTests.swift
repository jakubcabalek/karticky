import Foundation
import Testing
@testable import KartickyCore

private func entry(_ name: String, _ type: String, set: String = "dom", quantity: Int = 1) -> CardEntry {
    CardEntry(
        key: "\(name)-\(set):nonfoil",
        card: CardPrinting(json: ["id": .string("\(name)-\(set)"), "name": .string(name), "typeLine": .string(type)]),
        quantity: quantity, finish: .nonfoil, addedAt: nil
    )
}

@Test func shareTypeTakesFirstStatsTypeOfFrontFace() {
    #expect(deckShareType("Artifact Creature — Golem") == "Creature")
    #expect(deckShareType("Land Creature — Forest Dryad") == "Creature")
    #expect(deckShareType("Legendary Enchantment — Saga") == "Enchantment")
    #expect(deckShareType("Instant // Sorcery") == "Instant")
    #expect(deckShareType("Sorcery — Adventure // Creature") == "Sorcery")
    #expect(deckShareType("Basic Land — Forest") == "Land")
    #expect(deckShareType("Kindred Instant — Elf") == "Instant")
    #expect(deckShareType("Conspiracy") == nil)
}

@Test func shareSectionsGroupByTypeAndMergePrintings() throws {
    let deck = Deck(
        id: "d", name: "Marwyn", format: "commander",
        commander: [entry("Marwyn, the Nurturer", "Legendary Creature — Elf Druid")],
        main: [
            entry("Forest", "Basic Land — Forest", quantity: 20),
            entry("Forest", "Basic Land — Forest", set: "m21", quantity: 10),
            entry("Llanowar Elves", "Creature — Elf Druid"),
            entry("Elvish Mystic", "Creature — Elf Druid"),
            entry("Beast Within", "Instant"),
            entry("Sol Ring", "Artifact"),
            entry("Mystery", "Conspiracy")
        ],
        sideboard: [entry("Naturalize", "Instant", quantity: 2)],
        createdAt: "", updatedAt: ""
    )
    let sections = deckShareSections(deck)
    #expect(sections.map(\.title) == ["Velitel", "Tvorové", "Instanty", "Artefakty", "Země", "Ostatní", "Sideboard"])
    #expect(sections[1].lines.map(\.name) == ["Elvish Mystic", "Llanowar Elves"])
    let lands = try #require(sections.first { $0.title == "Země" })
    #expect(lands.lines == [DeckShareSection.Line(quantity: 30, name: "Forest")])
    #expect(lands.count == 30)
    #expect(sections.last?.count == 2)
}

@Test func shareSectionsNamePartners() {
    let deck = Deck(
        id: "d", name: "P", format: "commander",
        commander: [entry("Tymna the Weaver", "Legendary Creature"), entry("Thrasios, Triton Hero", "Legendary Creature")],
        createdAt: "", updatedAt: ""
    )
    #expect(deckShareSections(deck).map(\.title) == ["Velitelé"])
}
