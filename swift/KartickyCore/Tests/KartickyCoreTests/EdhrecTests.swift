import Foundation
import Testing
@testable import KartickyCore

// Doporučení z EDHREC. Fixture `EDHREC/marwyn-the-nurturer.json` je zkrácená skutečná odpověď
// (9. 12. 2026, po 4 kartách v šesti skupinách) a jedna skupina s rozbitými kartami.

private func page() throws -> EdhrecPage {
    let url = try #require(Bundle.module.url(forResource: "marwyn-the-nurturer", withExtension: "json", subdirectory: "Fixtures/EDHREC"))
    return try #require(Edhrec.parse(try JSONValue.parse(Data(contentsOf: url))))
}

private func entry(_ name: String) -> CardEntry {
    let card = CardPrinting(json: ["id": .string(name), "name": .string(name)])
    return addCard([], card, now: "2026-12-09T10:00:00.000Z")[0]
}

@Test func slugsLikeEdhrec() {
    #expect(Edhrec.slug("Atraxa, Praetors' Voice") == "atraxa-praetors-voice")
    #expect(Edhrec.slug("Yuriko, the Tiger's Shadow") == "yuriko-the-tigers-shadow")
    #expect(Edhrec.slug("Lim-Dûl the Necromancer") == "lim-dul-the-necromancer")
    #expect(Edhrec.slug("Esika, God of the Tree // The Prismatic Bridge") == "esika-god-of-the-tree")
    #expect(Edhrec.slug("  Marwyn, the Nurturer ") == "marwyn-the-nurturer")
    #expect(Edhrec.pageSlugs(commanders: ["Tymna the Weaver", "Kraum, Ludevic's Opus"])
        == ["kraum-ludevics-opus-tymna-the-weaver", "tymna-the-weaver", "kraum-ludevics-opus"])
    #expect(Edhrec.pageSlugs(commanders: []).isEmpty)
    #expect(Edhrec.url(slug: "marwyn-the-nurturer")?.absoluteString == "https://json.edhrec.com/pages/commanders/marwyn-the-nurturer.json")
}

@Test func parsesPage() throws {
    let page = try page()
    #expect(page.commander == "Marwyn, the Nurturer")
    #expect(page.decks == 8326)
    #expect(page.sections.map(\.tag) == ["newcards", "topcards", "highliftcards", "creatures", "instants", "lands"])
    #expect(page.sections.map(\.title).prefix(2) == ["Nové karty", "Nejhranější"])
    let elves = try #require(page.sections[1].cards.first)
    #expect(elves.name == "Llanowar Elves")
    #expect(elves.inclusion.map { $0 > 0 && $0 <= 1 } == true)
    #expect(elves.imageURL?.absoluteString.hasPrefix("https://cards.scryfall.io/normal/front/") == true)
    #expect(EdhrecCard(id: "sol-ring", name: "Sol Ring").imageURL == nil)
}

@Test func unexpectedShapeGivesNil() throws {
    #expect(Edhrec.parse(.object([:])) == nil)
    #expect(Edhrec.parse(try JSONValue.parse(#"{"container":{"json_dict":{"cardlists":[{"tag":"x","cardviews":[]}]}}}"#)) == nil)
}

@Test func recommendationsSkipDeckAndPutOwnedFirst() throws {
    let page = try page()
    var deck = Deck(id: "d", name: "Elfové", format: "commander", createdAt: "", updatedAt: "")
    deck.main = [entry("Llanowar Elves")]
    let sections = edhrecRecommendations(page, deck: deck, collection: [entry("Priest of Titania"), entry("Cavern of Souls")])
    let top = try #require(sections.first { $0.tag == "topcards" })
    #expect(top.cards.map(\.name) == ["Priest of Titania", "Elvish Archdruid", "Elvish Mystic"])
    let lands = try #require(sections.first { $0.tag == "lands" })
    #expect(lands.cards.first?.name == "Cavern of Souls")
    #expect(ownsCard(named: "cavern of souls", in: [entry("Cavern of Souls")]))
}
