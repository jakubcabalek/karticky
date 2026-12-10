import Foundation
import Testing
@testable import KartickyCore

// „Co poskládám ze sbírky“. Stránka velitele je fixture `EDHREC/marwyn-the-nurturer.json` (zkrácená skutečná).

private func card(
    _ name: String, type: String = "Creature — Elf Druid", identity: [String] = ["G"], text: String? = nil,
    legal: [String: String] = [:], cmc: Double = 2
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string("id-" + name), "name": .string(name), "typeLine": .string(type),
        "colorIdentity": .array(identity.map(JSONValue.string)), "legalities": .object(legal.mapValues(JSONValue.string)),
        "cmc": .number(cmc),
    ]
    if let text { json["oracleText"] = .string(text) }
    return CardPrinting(json: json)
}

private func collection(_ cards: [CardPrinting], quantity: Int = 1) -> [CardEntry] {
    cards.reduce([]) { addCard($0, $1, quantity: quantity, now: "2026-12-10T10:00:00.000Z") }
}

@Test func commanderCandidatesRankedByFittingCards() {
    let cards = collection([
        card("Marwyn, the Nurturer", type: "Legendary Creature — Elf Druid"),
        card("Atraxa, Praetors' Voice", type: "Legendary Creature — Phyrexian Angel Horror", identity: ["W", "U", "B", "G"]),
        card("Grist, the Hunger Tide", type: "Legendary Planeswalker — Grist", identity: ["B", "G"], text: "Grist, the Hunger Tide can be your commander."),
        card("Banned Legend", type: "Legendary Creature — Human", identity: ["G"], legal: ["commander": "banned"]),
        card("Llanowar Elves"), card("Counterspell", type: "Instant", identity: ["U"]),
        card("Forest", type: "Basic Land — Forest"),
    ])
    let candidates = CollectionBuild.candidates(cards)
    #expect(candidates.map(\.card.name) == ["Atraxa, Praetors' Voice", "Grist, the Hunger Tide", "Marwyn, the Nurturer"])
    // Atraxa: Marwyn, Grist, Banned Legend (velitelem být nemůže, kartou v balíčku ano), Llanowar, Counterspell.
    #expect(candidates[0].fitting == 5)
    #expect(candidates[2].fitting == 2)
    #expect(CollectionBuild.candidates(cards, limit: 1).count == 1)
}

@Test func commanderPlanCountsOwnedRecommendations() throws {
    let url = try #require(Bundle.module.url(forResource: "marwyn-the-nurturer", withExtension: "json", subdirectory: "Fixtures/EDHREC"))
    let page = try #require(Edhrec.parse(try JSONValue.parse(Data(contentsOf: url))))
    let mine = collection([card("Llanowar Elves"), card("Priest of Titania"), card("Marwyn, the Nurturer"), card("Sol Ring")])
    let plan = CollectionBuild.commanderPlan(page, commander: "Marwyn, the Nurturer", collection: mine, size: 10)
    #expect(plan.ownedCount == 2)
    #expect(Set(plan.owned.map(\.name)) == ["Llanowar Elves", "Priest of Titania"])
    #expect(plan.owned.count + plan.missing.count == 10)
    #expect(!plan.missing.contains { $0.name == "Marwyn, the Nurturer" || $0.name == "Llanowar Elves" })
    let inclusions = plan.missing.map { $0.inclusion ?? 0 }
    #expect(zip(inclusions, inclusions.dropFirst()).allSatisfy { $0 >= $1 })
    let all = Set(page.sections.flatMap(\.cards).map(\.name))
    #expect(CollectionBuild.commanderPlan(page, commander: "x", collection: [], size: 500).missing.count == all.count)
}

@Test func themesFromTribesAndArtifacts() throws {
    var cards = (1...7).map { card("Elf \($0)", type: "Creature — Elf Warrior") }
    cards.append(card("Elvish Lord", type: "Enchantment", text: "Elves you control get +1/+1."))
    cards.append(card("Blue Elf", type: "Creature — Elf Wizard", identity: ["U"]))
    cards += (1...8).map { card("Trinket \($0)", type: "Artifact", identity: []) }
    cards.append(card("Forest", type: "Basic Land — Forest"))
    let themes = CollectionBuild.themes(collection(cards), minimum: 8)
    let elves = try #require(themes.first { $0.kind == .tribe("Elf") })
    #expect(elves.title == "Elfové")
    #expect(elves.colors == ["G"])
    // 7 elfů + lord z textu; modrý elf je mimo barvy (1 z 9 je pod čtvrtinou).
    #expect(elves.cards.count == 8)
    #expect(!elves.cards.contains { $0.name == "Blue Elf" })
    let artifacts = try #require(themes.first { $0.kind == .artifacts })
    #expect(artifacts.colors.isEmpty && artifacts.title == "Artefakty")
    #expect(!themes.contains { $0.kind == .tribe("Warrior") })
    #expect(CollectionBuild.themes(collection(cards), minimum: 20).isEmpty)
}

@Test func themeColorsAndBasicLands() {
    let mixed = [card("a", identity: ["G"]), card("b", identity: ["G", "U"]), card("c", identity: ["R"]), card("d", identity: ["G"])]
    #expect(CollectionBuild.themeColors(mixed) == ["U", "R", "G"])
    let lands = collection([card("Forest", type: "Basic Land — Forest")], quantity: 30)
        + collection([card("Island", type: "Basic Land — Island")], quantity: 5)
    let picked = CollectionBuild.basicLands(for: ["U", "G"], in: lands)
    #expect(picked.map(\.card.name) == ["Island", "Forest"])
    #expect(picked.map(\.quantity) == [5, 12])
    #expect(CollectionBuild.basicLands(for: [], in: lands).isEmpty)
}
