import Foundation
import Testing
@testable import KartickyCore

private func card(_ id: String, price: Double) -> JSONValue {
    .object([
        "id": .string(id), "name": .string("Swords to Plowshares"), "setName": .string("Dominaria Remastered Commander"),
        "oracleText": .string("Exile target creature. Its controller gains life equal to its power."),
        "legalities": .object(["commander": .string("legal"), "standard": .string("not_legal")]),
        "colors": .array([.string("W")]), "prices": .object(["eur": .number(price)]), "neznáme": .bool(true),
    ])
}

private func entry(_ key: String, _ card: JSONValue) -> JSONValue {
    .object(["key": .string(key), "quantity": .number(1), "finish": .string("nonfoil"), "card": card])
}

@Test func sharedLibraryIsTheSameLibrary() throws {
    let json = JSONValue.object([
        "version": .number(1),
        "collection": .array([entry("a:nonfoil", card("a", price: 1)), entry("b:nonfoil", card("b", price: 2))]),
        "wishlist": .array([entry("a:nonfoil", card("a", price: 9))]),
        "decks": .array([.object([
            "id": .string("d"), "name": .string("Bílý"), "format": .string("commander"),
            "commander": .array([]), "main": .array([entry("a:nonfoil", card("a", price: 1))]),
            "createdAt": .string("2026-12-01"), "updatedAt": .string("2026-12-01"),
        ])]),
    ])
    let plain = normalizeLibrary(json)
    let shared = try Library.decode(json.serialized())
    #expect(shared == plain)
    #expect(shared.encoded() == plain.encoded())
    // Stejné id s jinou cenou zůstane jiné.
    #expect(shared.wishlist[0].card.prices.eur == 9)
    #expect(shared.collection[0].card.prices.eur == 1)
}

@Test func changingSharedCardLeavesOthersAlone() throws {
    let printing = try #require(CardEntry(json: entry("a", card("a", price: 1)))?.card)
    var cards = sharingRepeatedData([printing, printing])
    #expect(cards == [printing, printing])
    cards[0].prices = CardPrices(eur: 5)
    #expect(cards[1].prices.eur == 1)
}

@Test func recentValuesDropTheOldest() {
    var recent = RecentValues<Int>(limit: 2)
    recent["a"] = 1
    recent["b"] = 2
    recent["a"] = 3
    recent["c"] = 4
    #expect(recent["a"] == 3)
    #expect(recent["b"] == nil)
    #expect(recent["c"] == 4)
    recent["c"] = nil
    #expect(recent["c"] == nil)
}
