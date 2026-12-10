import Foundation
import Testing
@testable import KartickyCore

private func printing(_ name: String, set: String = "dom", type: String = "Instant") -> CardPrinting {
    CardPrinting(json: [
        "id": .string("\(name)-\(set)"), "oracleId": .string("o-\(name)"), "name": .string(name), "typeLine": .string(type)
    ])
}

private func entry(_ name: String, set: String = "dom", type: String = "Instant", quantity: Int = 1) -> CardEntry {
    let card = printing(name, set: set, type: type)
    return CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private func deck(_ id: String, commander: [CardEntry] = [], main: [CardEntry], sideboard: [CardEntry] = []) -> Deck {
    Deck(id: id, name: "Balíček \(id)", format: "commander", commander: commander, main: main, sideboard: sideboard,
         createdAt: "", updatedAt: "")
}

private let sample = Library(
    collection: [entry("Sol Ring", quantity: 1), entry("Swords", set: "a25", quantity: 1), entry("Counterspell", quantity: 3)],
    decks: [
        deck("a", main: [entry("Sol Ring"), entry("Swords"), entry("Forest", type: "Basic Land — Forest", quantity: 30),
                         entry("Counterspell")]),
        deck("b", commander: [entry("Sol Ring", set: "c21")], main: [entry("Swords", set: "2xm"),
                                                                     entry("Forest", type: "Basic Land — Forest", quantity: 20)]),
        deck("c", main: [entry("Sol Ring"), entry("Counterspell")], sideboard: [entry("Swords")])
    ]
)

@Test func usageListsDecksWithAnyPrinting() {
    let usage = deckUsage(sample, printing("Swords", set: "xyz"))
    #expect(usage.map(\.deckId) == ["a", "b", "c"])
    #expect(usage.allSatisfy { $0.quantity == 1 })
    #expect(deckUsage(sample, printing("Nothing")).isEmpty)
}

@Test func conflictsCountOnlyCardsShortAcrossDecks() {
    let conflicts = deckConflicts(sample)
    // Sol Ring: 3 balíčky, 1 kus; Swords: 3 balíčky, 1 kus. Counterspell má 3 kusy na 2 balíčky, Forest je základní země.
    #expect(conflicts.map(\.card.name) == ["Sol Ring", "Swords"])
    let solRing = conflicts[0]
    #expect(solRing.needed == 3)
    #expect(solRing.owned == 1)
    #expect(solRing.shortfall == 2)
    #expect(solRing.decks.map(\.deckId) == ["a", "b", "c"])
}

@Test func singleDeckShortageIsNotAConflict() {
    let library = Library(decks: [deck("a", main: [entry("Bolt", quantity: 4)])])
    #expect(deckConflicts(library).isEmpty)
}

@Test func conflictsSortByShortfall() {
    let library = Library(decks: [
        deck("a", main: [entry("Alpha"), entry("Beta", quantity: 2)]),
        deck("b", main: [entry("Alpha"), entry("Beta", quantity: 2)])
    ])
    #expect(deckConflicts(library).map(\.card.name) == ["Beta", "Alpha"])
}

@Test func basicLandDetectionUsesFrontFace() {
    #expect(isBasicLand(printing("Forest", type: "Basic Land — Forest")))
    #expect(isBasicLand(printing("Snow-Covered Island", type: "Basic Snow Land — Island")))
    #expect(!isBasicLand(printing("Command Tower", type: "Land")))
    #expect(!isBasicLand(printing("X", type: "Creature // Basic Land")))
}

@Test func wishShortfallAddsOnlyWhatIsMissingFromWishlist() {
    var library = sample
    library.wishlist = [entry("Swords", quantity: 1)]
    let result = wishConflictShortfall(library, now: "2026-12-09T00:00:00.000Z")
    #expect(copiesOf(result.wishlist, printing("Sol Ring")) == 2)
    #expect(copiesOf(result.wishlist, printing("Swords")) == 2)
    let again = wishConflictShortfall(result, now: "2026-12-09T00:00:00.000Z")
    #expect(again.wishlist == result.wishlist)
}

@Test func shortfallOfOneCardCountsEveryDeck() {
    #expect(deckShortfall(sample, printing("Sol Ring")) == 2)
    #expect(deckShortfall(sample, printing("Counterspell")) == 0)
    let single = Library(decks: [deck("a", main: [entry("Bolt", quantity: 4)])])
    #expect(deckShortfall(single, printing("Bolt")) == 4)
    let wished = wishAtLeast(single, printing("Bolt", set: "m10"), 4, now: "t")
    #expect(copiesOf(wished.wishlist, printing("Bolt")) == 4)
    #expect(wishAtLeast(wished, printing("Bolt"), 3, now: "t") == wished)
}
