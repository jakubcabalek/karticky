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

private func deck(_ id: String, kind: DeckKind, _ main: [CardEntry]) -> Deck {
    var deck = Deck(id: id, name: "Balíček \(id)", format: "commander", main: main, createdAt: "", updatedAt: "")
    deck.kind = kind
    return deck
}

private let library = Library(
    collection: [entry("Sol Ring", set: "c21", quantity: 2), entry("Counterspell", quantity: 1)],
    wishlist: [entry("Rhystic Study", quantity: 1)],
    decks: [
        deck("online", kind: .online, [
            entry("Sol Ring"), entry("Counterspell"), entry("Rhystic Study"),
            entry("Forest", type: "Basic Land — Forest", quantity: 30)
        ]),
        deck("doma", kind: .physical, [entry("Sol Ring"), entry("Counterspell", set: "mh2", quantity: 2)]),
        deck("druhy", kind: .online, [entry("Sol Ring"), entry("Rhystic Study")])
    ]
)

@Test func shoppingCountsEachCardOnceAcrossDecks() {
    let list = shoppingList(library)
    // Sol Ring: 3 balíčky, 2 ve sbírce → 1. Counterspell: 3 potřeba, 1 má → 2. Rhystic: 2. Forest se nepočítá.
    #expect(list.items.map(\.card.name) == ["Counterspell", "Rhystic Study", "Sol Ring"])
    #expect(list.items.map(\.missing) == [2, 2, 1])
    #expect(list.totalMissing == 5)
    #expect(list.items[1].inWishlist == 1)
    #expect(list.notInWishlist == 4)
}

@Test func ownedCopiesGoToPhysicalDecksFirst() {
    let groups = shoppingList(library).groups
    // Fyzický balíček dostane Sol Ring a Counterspell ze sbírky jako první, ale Counterspellů má jen 1 ze 2.
    #expect(groups.map(\.deckId) == ["doma", "online", "druhy"])
    #expect(groups[0].items.map(\.card.name) == ["Counterspell"])
    #expect(groups[0].missing == 1)
    #expect(groups[1].items.map(\.card.name) == ["Counterspell", "Rhystic Study"])
    #expect(groups[2].items.map(\.card.name) == ["Sol Ring", "Rhystic Study"])
}

@Test func nothingToBuyWhenEverythingIsOwned() {
    let owned = Library(collection: [entry("Bolt", quantity: 4)], decks: [deck("a", kind: .online, [entry("Bolt", quantity: 4)])])
    let list = shoppingList(owned)
    #expect(list.items.isEmpty)
    #expect(list.groups.isEmpty)
}

@Test func wishShoppingListFillsWishlistOnce() {
    let wished = wishShoppingList(library, now: "t")
    #expect(copiesOf(wished.wishlist, printing("Rhystic Study")) == 2)
    #expect(copiesOf(wished.wishlist, printing("Counterspell")) == 2)
    #expect(copiesOf(wished.wishlist, printing("Sol Ring")) == 1)
    #expect(shoppingList(wished).notInWishlist == 0)
    #expect(wishShoppingList(wished, now: "t") == wished)
}
