import Foundation
import Testing
@testable import KartickyCore

private func entry(_ id: String, type: String, cost: String = "", identity: [String] = [], quantity: Int = 1) -> CardEntry {
    CardEntry(
        key: "\(id):nonfoil",
        card: CardPrinting(json: [
            "id": .string(id), "name": .string(id), "typeLine": .string(type), "manaCost": .string(cost),
            "colorIdentity": .array(identity.map(JSONValue.string))
        ]),
        quantity: quantity, finish: .nonfoil, addedAt: nil
    )
}

@Test func hypergeometricOdds() {
    // 37 zemí ve 99 kartách: přesně 0 zemí v sedmi ≈ 3,3 %.
    let none = drawProbability(deckSize: 99, successes: 37, exactly: 0)
    #expect(abs(none - 0.0330) < 0.001)
    let all = drawProbability(deckSize: 99, successes: 37, in: 0...7)
    #expect(abs(all - 1) < 1e-9)
    let good = drawProbability(deckSize: 99, successes: 37, in: 2...4)
    #expect(good > 0.7 && good < 0.8)
    #expect(drawProbability(deckSize: 5, successes: 2, hand: 7, exactly: 1) == 0)
}

@Test func pipsAndBalance() {
    #expect(manaPips("{1}{W}{W/U}{B/P}{2/G}") == ["W": 2, "U": 1, "B": 1, "G": 1])
    let deck = Deck(
        id: "d", name: "D", format: "commander",
        main: [
            entry("bolt", type: "Instant", cost: "{R}", quantity: 2),
            entry("helix", type: "Instant", cost: "{R}{W}"),
            entry("mountain", type: "Basic Land — Mountain", identity: ["R"], quantity: 10),
            entry("plateau", type: "Land — Mountain Plains", identity: ["R", "W"])
        ],
        createdAt: "", updatedAt: ""
    )
    #expect(colorBalance(deck) == [ColorBalance(color: "W", pips: 1, sources: 1), ColorBalance(color: "R", pips: 3, sources: 11)])
    #expect(landCount(deck) == 11)
    #expect(recommendedLands(.commander) == 36...38)
}

@Test func duplicateIsOnlineCopy() {
    var deck = Deck(id: "a", name: "Atraxa", format: "commander", main: [entry("x", type: "Instant")], createdAt: "", updatedAt: "")
    deck.kind = .physical
    let library = duplicateDeck(Library(decks: [deck]), "a", id: "b", now: "2026-12-09T00:00:00.000Z")
    #expect(library.decks.count == 2)
    #expect(library.decks[1].name == "Atraxa (kopie)")
    #expect(library.decks[1].kind == .online)
    #expect(library.decks[1].main == deck.main)
    #expect(library.decks[0].kind == .physical)
}
