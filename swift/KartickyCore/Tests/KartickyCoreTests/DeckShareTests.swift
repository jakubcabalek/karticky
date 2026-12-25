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
    #expect(primaryCardType("Artifact Creature — Golem") == "Creature")
    #expect(primaryCardType("Land Creature — Forest Dryad") == "Creature")
    #expect(primaryCardType("Legendary Enchantment — Saga") == "Enchantment")
    #expect(primaryCardType("Instant // Sorcery") == "Instant")
    #expect(primaryCardType("Sorcery — Adventure // Creature") == "Sorcery")
    #expect(primaryCardType("Basic Land — Forest") == "Land")
    #expect(primaryCardType("Kindred Instant — Elf") == "Instant")
    #expect(primaryCardType("Conspiracy") == nil)
}

@Test func cardTypeGroupsKeepInputOrderAndPutUnknownLast() {
    let types = ["Conspiracy", "Basic Land — Forest", "Creature — Elf", "Artifact Creature — Golem", "Instant"]
    let groups = groupedByCardType(types, typeLine: \.self)
    #expect(groups.map(\.title) == ["Tvorové", "Instanty", "Země", "Ostatní"])
    #expect(groups.first?.items == ["Creature — Elf", "Artifact Creature — Golem"])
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
