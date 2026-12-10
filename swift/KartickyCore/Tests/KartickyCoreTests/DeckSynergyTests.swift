import Foundation
import Testing
@testable import KartickyCore

// „Hodí se k balíčku“. Fixtures `EDHREC/card-llanowar-elves.json` a `card-elvish-archdruid.json` jsou
// zkrácené skutečné stránky karet z EDHREC (10. 12. 2026, po 5 kartách v pěti seznamech a 2 velitelé).

private func cardPage(_ name: String) throws -> EdhrecCardPage {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/EDHREC"))
    return try #require(Edhrec.parseCardPage(try JSONValue.parse(Data(contentsOf: url))))
}

private func printing(
    _ name: String, type: String = "Creature — Elf Druid", identity: [String] = ["G"],
    legal: [String: String] = [:], keywords: [String] = []
) -> CardPrinting {
    CardPrinting(json: [
        "id": .string("id-" + name), "name": .string(name), "typeLine": .string(type),
        "colorIdentity": .array(identity.map(JSONValue.string)),
        "legalities": .object(legal.mapValues(JSONValue.string)),
        "keywords": .array(keywords.map(JSONValue.string)),
    ])
}

private func entry(_ card: CardPrinting, at time: String = "2026-12-09T10:00:00.000Z") -> CardEntry {
    addCard([], card, now: time)[0]
}

private func deck(_ format: DeckFormat = .commander, commander: [CardPrinting] = [], main: [CardPrinting]) -> Deck {
    var deck = Deck(id: "d", name: "Elfové", format: format.rawValue, createdAt: "", updatedAt: "")
    deck.commander = commander.map { entry($0) }
    deck.main = main.enumerated().map { entry($1, at: "2026-12-09T10:00:0\($0).000Z") }
    return deck
}

@Test func parsesCardPageWithoutCommanders() throws {
    let page = try cardPage("card-llanowar-elves")
    #expect(page.card == "Llanowar Elves")
    #expect(!page.cards.contains { $0.name == "Lathril, Blade of the Elves" })
    #expect(page.cards.first?.name == "Druid of the Anima")
    let fyndhorn = try #require(page.cards.first { $0.name == "Fyndhorn Elves" })
    #expect(fyndhorn.lift.map { $0 > 4 } == true)
    #expect(fyndhorn.inclusion.map { $0 > 0.4 && $0 < 0.42 } == true)
    #expect(Set(page.cards.map(\.name)).count == page.cards.count)
    #expect(Edhrec.cardURL(slug: "llanowar-elves")?.absoluteString == "https://json.edhrec.com/pages/cards/llanowar-elves.json")
    #expect(Edhrec.parseCardPage(.object([:])) == nil)
}

@Test func weightIgnoresBelowAverageAndCapsLift() {
    #expect(Synergy.weight(EdhrecCoCard(id: "a", name: "Command Tower", lift: 0.9, decks: 80, potentialDecks: 100)) == 0)
    #expect(Synergy.weight(EdhrecCoCard(id: "b", name: "Claws", lift: 52, decks: 10, potentialDecks: 100)) == 0.4)
    #expect(Synergy.weight(EdhrecCoCard(id: "c", name: "Bez liftu", decks: 30, potentialDecks: 100)) == 0.3)
    #expect(Synergy.weight(EdhrecCoCard(id: "d", name: "Bez čísel", lift: 3)) == 0)
}

@Test func sourcesSkipLandsNewestFirst() {
    let deck = deck(
        commander: [printing("Marwyn, the Nurturer", type: "Legendary Creature — Elf Druid")],
        main: [printing("Llanowar Elves"), printing("Forest", type: "Basic Land — Forest"), printing("Elvish Archdruid")]
    )
    #expect(Synergy.sources(deck) == ["Marwyn, the Nurturer", "Elvish Archdruid", "Llanowar Elves"])
    #expect(Synergy.sources(deck, limit: 2) == ["Marwyn, the Nurturer", "Elvish Archdruid"])
}

@Test func suggestionsSumOverDeckCards() throws {
    let llanowar = try cardPage("card-llanowar-elves"), archdruid = try cardPage("card-elvish-archdruid")
    let deck = deck(main: [printing("Llanowar Elves"), printing("Elvish Archdruid"), printing("Heroic Intervention", type: "Instant")])
    let suggestions = Synergy.suggestions(pages: [("Llanowar Elves", llanowar), ("Elvish Archdruid", archdruid)], deck: deck)
    // Fyndhorn Elves: na obou stránkách → první, s oběma důvody.
    let first = try #require(suggestions.first)
    #expect(first.name == "Fyndhorn Elves")
    #expect(first.reasons == ["Elvish Archdruid", "Llanowar Elves"])
    // Co už v balíčku je, ani pod lift 1 (Command Tower, Arcane Signet), se nenavrhuje.
    let names = Set(suggestions.map(\.name))
    #expect(!names.contains("Heroic Intervention"))
    #expect(!names.contains("Command Tower") && !names.contains("Arcane Signet"))
    #expect(names.contains("Elvish Warmaster"))
    #expect(zip(suggestions, suggestions.dropFirst()).allSatisfy { $0.score >= $1.score })
}

@Test func picksFilterByColorsFormatAndGroupOwnedFirst() {
    let suggestions = [
        SynergySuggestion(id: "1", name: "Fyndhorn Elves", score: 3, reasons: ["Llanowar Elves"]),
        SynergySuggestion(id: "2", name: "Swords to Plowshares", score: 2.5, reasons: ["Llanowar Elves"]),
        SynergySuggestion(id: "3", name: "Beast Within", score: 2, reasons: ["Llanowar Elves"]),
        SynergySuggestion(id: "4", name: "Elvish Warmaster", score: 1.5, reasons: ["Elvish Archdruid"]),
        SynergySuggestion(id: "5", name: "Hullbreaker Horror", score: 1, reasons: []),
        SynergySuggestion(id: "6", name: "Unknown Card", score: 0.9, reasons: []),
    ]
    let legal = ["commander": "legal", "modern": "legal"]
    let cards = [
        "fyndhorn elves": printing("Fyndhorn Elves", legal: ["commander": "legal", "modern": "not_legal"]),
        "swords to plowshares": printing("Swords to Plowshares", type: "Instant", identity: ["W"], legal: legal),
        "beast within": printing("Beast Within", type: "Instant", legal: legal),
        "elvish warmaster": printing("Elvish Warmaster", legal: legal),
        "hullbreaker horror": printing("Hullbreaker Horror", identity: ["U"], legal: legal),
    ]
    let commanderDeck = deck(commander: [printing("Marwyn, the Nurturer")], main: [printing("Llanowar Elves")])
    let picks = Synergy.picks(suggestions, cards: cards, deck: commanderDeck, collection: [entry(printing("Elvish Warmaster"))])
    #expect(picks.map(\.suggestion.name) == ["Fyndhorn Elves", "Beast Within", "Elvish Warmaster"])
    let groups = Synergy.groups(picks)
    #expect(groups.map(\.title) == ["Tvorové", "Instanty"])
    #expect(groups[0].picks.map(\.suggestion.name) == ["Elvish Warmaster", "Fyndhorn Elves"])
    #expect(groups[0].picks[0].owned)

    // Modern bez velitele: barvy podle karet v balíčku (G + U), Fyndhorn Elves není v Modernu.
    let modern = deck(.modern, main: [printing("Llanowar Elves"), printing("Merfolk", identity: ["U"])])
    let modernPicks = Synergy.picks(suggestions, cards: cards, deck: modern, collection: [])
    #expect(modernPicks.map(\.suggestion.name) == ["Beast Within", "Elvish Warmaster", "Hullbreaker Horror"])
    #expect(Synergy.picks(suggestions, cards: cards, deck: modern, collection: [], limit: 1).count == 1)
}

@Test func fallbackFindsTribeAndKeyword() throws {
    let pauper = deck(.pauper, main: [
        printing("Llanowar Elves", legal: ["pauper": "legal"]),
        printing("Elvish Mystic"),
        printing("Wirewood Symbiote", type: "Creature — Insect"),
        printing("Quirion Ranger", type: "Creature — Elf", keywords: ["Flying"]),
        printing("Forest", type: "Basic Land — Forest"),
    ])
    let fallback = try #require(Synergy.fallback(pauper))
    #expect(fallback.themes == [.tribe("Elf")])
    #expect(fallback.query == "t:elf -t:basic legal:pauper id<=g")
    let results = [printing("Llanowar Elves"), printing("Elvish Visionary", type: "Creature — Elf Shaman"), printing("Timberwatch Elf", type: "Creature — Elf")]
    let suggestions = Synergy.fallbackSuggestions(results, fallback: fallback, deck: pauper)
    #expect(suggestions.map(\.name) == ["Elvish Visionary", "Timberwatch Elf"])
    #expect(suggestions[0].reasons == ["Llanowar Elves", "Elvish Mystic"])
    #expect(suggestions[0].score > suggestions[1].score)

    let both = Deck(id: "x", name: "x", format: "casual", main: (1...3).map { entry(printing("Bird \($0)", type: "Creature — Elf Bird", keywords: ["Flying"])) }, createdAt: "", updatedAt: "")
    #expect(Synergy.fallback(both)?.query == "(t:bird or keyword:\"flying\") -t:basic id<=g")
    #expect(Synergy.fallback(deck(main: [printing("Llanowar Elves")])) == nil)
}
