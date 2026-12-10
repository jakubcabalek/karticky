import Foundation
import Testing
@testable import KartickyCore

// Balíček z odkazu. Fixtures jsou zkrácené skutečné odpovědi (10. 12. 2026): Archidekt balíček č. 1
// (celý, 17 karet) a Moxfield „Winota: Snowball Stax“ (po třech kartách z každé části, plus oboustranná země).

private func fixture(_ name: String) throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/DeckLinks"))
    return try JSONValue.parse(Data(contentsOf: url))
}

@Test func findsDeckLinks() {
    #expect(DeckLink.find(in: "https://archidekt.com/decks/1234567/my_fungus_deck") == DeckLink(site: .archidekt, id: "1234567"))
    #expect(DeckLink.find(in: "www.archidekt.com/decks/42") == DeckLink(site: .archidekt, id: "42"))
    #expect(DeckLink.find(in: "Mrkni na tohle: https://archidekt.com/decks/42#Main a dej vědět")
        == DeckLink(site: .archidekt, id: "42"))
    #expect(DeckLink.find(in: "https://moxfield.com/decks/j-0aJlxuOUm9FnKRvJcfZw")
        == DeckLink(site: .moxfield, id: "j-0aJlxuOUm9FnKRvJcfZw"))
    #expect(DeckLink.find(in: "https://www.moxfield.com/decks/j-0aJlxuOUm9FnKRvJcfZw/primer?x=1")
        == DeckLink(site: .moxfield, id: "j-0aJlxuOUm9FnKRvJcfZw"))
    #expect(DeckLink.find(in: "https://archidekt.com/search/decks") == nil)
    #expect(DeckLink.find(in: "https://moxfield.com/decks/public") == nil)
    #expect(DeckLink.find(in: "https://example.com/decks/42") == nil)
    #expect(DeckLink.find(in: "1 Sol Ring (C21) 263") == nil)
    #expect(DeckLink.isOnlyLink("  https://archidekt.com/decks/42/x \n"))
    #expect(!DeckLink.isOnlyLink("1 Sol Ring\nhttps://archidekt.com/decks/42"))
    #expect(DeckLink(site: .archidekt, id: "42").apiURL?.absoluteString == "https://archidekt.com/api/decks/42/")
    #expect(DeckLink(site: .moxfield, id: "AbC-1").apiURL?.absoluteString == "https://api2.moxfield.com/v3/decks/all/AbC-1")
}

@Test func readsArchidekt() throws {
    let deck = try #require(DeckLink(site: .archidekt, id: "1").read(try fixture("archidekt-1")))
    #expect(deck.name == "Fun With Fungus")
    #expect(deck.format == .commander)
    #expect(deck.cardCount == 17)
    #expect(deck.lines.filter { $0.board == .commander }.map(\.name) == ["Thelon of Havenwood"])
    let crypt = try #require(deck.lines.first { $0.name == "Mana Crypt" })
    #expect(crypt.finish == .foil && crypt.set == "mps" && crypt.number == "16" && crypt.board == .main)
    #expect(deck.lines.contains { $0.name == "Thallid" && $0.number == "74a" })
    // Text projde stejným čtením jako vložený export.
    let parsed = parseDecklist(deck.text, commander: true)
    #expect(parsed.unreadable.isEmpty)
    #expect(parsed.lines == deck.lines)
    #expect(deck.text.hasPrefix("Commander\n1 Thelon of Havenwood (TSP) 227\n\nDeck\n"))
    #expect(deck.text.contains("1 Mana Crypt (MPS) 16 *F*"))
    #expect(deck.text.contains("1 Westvale Abbey // Ormendahl, Profane Prince (SOI) 281"))
}

@Test func archidektCategoriesOutsideDeck() throws {
    let json = try JSONValue.parse("""
    {"name": "Test", "deckFormat": 99,
     "categories": [{"name": "Commander", "includedInDeck": true, "isPremier": true},
                    {"name": "Ramp", "includedInDeck": true, "isPremier": false},
                    {"name": "Maybeboard", "includedInDeck": false, "isPremier": false},
                    {"name": "Sideboard", "includedInDeck": false, "isPremier": false}],
     "cards": [
      {"quantity": 1, "categories": ["Ramp", "Maybeboard"], "modifier": "Etched",
       "card": {"collectorNumber": "263", "edition": {"editioncode": "c21"}, "oracleCard": {"name": "Sol Ring"}}},
      {"quantity": 2, "categories": ["Maybeboard"], "modifier": "Normal",
       "card": {"collectorNumber": "1", "edition": {"editioncode": "lea"}, "oracleCard": {"name": "Black Lotus"}}},
      {"quantity": 3, "categories": ["Sideboard"], "modifier": "Normal",
       "card": {"collectorNumber": "x/y", "edition": {"editioncode": "2xm"}, "oracleCard": {"name": "Swords to Plowshares"}}},
      {"quantity": 0, "categories": null, "card": {"oracleCard": {"name": "Nic"}}}
     ]}
    """)
    let deck = try #require(DeckLink(site: .archidekt, id: "9").read(json))
    #expect(deck.format == nil)
    #expect(deck.lines == [
        DeckLine(quantity: 1, name: "Sol Ring", set: "c21", number: "263", finish: .foil, board: .main),
        DeckLine(quantity: 3, name: "Swords to Plowshares", set: "2xm", number: nil, board: .sideboard),
    ])
    #expect(parseDecklist(deck.text).lines == deck.lines)
}

@Test func readsMoxfield() throws {
    let deck = try #require(DeckLink(site: .moxfield, id: "j-0aJlxuOUm9FnKRvJcfZw").read(try fixture("moxfield-winota")))
    #expect(deck.name == "Winota: Snowball Stax")
    #expect(deck.format == .commander)
    #expect(deck.lines.filter { $0.board == .commander }
        == [DeckLine(quantity: 1, name: "Winota, Joiner of Forces", set: "iko", number: "349", finish: .foil, board: .commander)])
    #expect(deck.lines.filter { $0.board == .main }.map(\.name)
        == ["Command Tower", "Gingerbrute", "Mountain", "Needleverge Pathway // Pillarverge Pathway"])
    #expect(deck.lines.filter { $0.board == .sideboard }.count == 3)
    #expect(!deck.lines.contains { $0.name == "Heliod's Intervention" })
    let parsed = parseDecklist(deck.text, commander: true)
    #expect(parsed.unreadable.isEmpty)
    #expect(parsed.lines == deck.lines)
    #expect(DeckLink(site: .moxfield, id: "x").read(.object([:])) == nil)
}
