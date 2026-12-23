import Foundation
import Testing
@testable import KartickyCore

private func printing(_ id: String, name: String, type: String, oracle: String = "", oracleId: String? = nil) -> CardPrinting {
    var json: [String: JSONValue] = ["id": .string(id), "name": .string(name), "typeLine": .string(type), "oracleText": .string(oracle)]
    if let oracleId { json["oracleId"] = .string(oracleId) }
    return CardPrinting(json: json)
}

@Test func copyLimitsFollowTheFormat() {
    let ring = printing("r1", name: "Sol Ring", type: "Artifact")
    #expect(deckCopyLimit(.commander, ring) == 1)
    #expect(deckCopyLimit(.modern, ring) == 4)
    #expect(deckCopyLimit(.casual, ring) == nil)
    #expect(deckCopyLimit(.commander, printing("i", name: "Island", type: "Basic Land — Island")) == nil)
    #expect(deckCopyLimit(.commander, printing("w", name: "Snow-Covered Wastes", type: "Basic Snow Land")) == nil)
    let rats = printing("p", name: "Persistent Petitioners", type: "Creature — Human Advisor",
                        oracle: "A deck can have any number of cards named Persistent Petitioners.")
    #expect(deckCopyLimit(.commander, rats) == nil)
}

@Test func copiesAreCountedByNameAcrossPrintingsAndBoards() {
    // Jiný tisk (jiné id, bez oracleId ve starých datech) je pořád stejná karta.
    let old = printing("old", name: "Sol Ring", type: "Artifact")
    let new = printing("new", name: "Sol Ring", type: "Artifact", oracleId: "o-ring")
    let entry = { (card: CardPrinting, quantity: Int) in
        CardEntry(key: "\(card.id):nonfoil", card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
    }
    let deck = Deck(
        id: "d", name: "D", format: "modern",
        main: [entry(old, 2)], sideboard: [entry(new, 1)], createdAt: "", updatedAt: ""
    )
    #expect(copiesInDeck(deck, new) == 3)
    #expect(copiesInDeck(deck, printing("x", name: "Mana Crypt", type: "Artifact")) == 0)
}

@Test func fullDeckAndDefaultBoard() {
    let entry = { (card: CardPrinting) in CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil) }
    let ring = printing("r", name: "Sol Ring", type: "Artifact")
    let atraxa = printing("a", name: "Atraxa", type: "Legendary Creature — Phyrexian")
    let sheoldred = printing("s", name: "Sheoldred", type: "Legendary Creature — Phyrexian")
    let empty = Deck(id: "d", name: "D", format: "commander", createdAt: "", updatedAt: "")
    #expect(!deckIsFull(empty, for: ring))
    #expect(defaultBoard(empty, for: atraxa) == .commander)
    #expect(defaultBoard(empty, for: ring) == .main)
    var led = empty
    led.commander = [entry(atraxa)]
    led.main = [entry(ring)]
    #expect(deckIsFull(led, for: ring))
    #expect(deckIsFull(led, for: atraxa))
    #expect(defaultBoard(led, for: sheoldred) == .main)
    let modern = Deck(id: "m", name: "M", format: "modern", main: [entry(ring)], createdAt: "", updatedAt: "")
    #expect(!deckIsFull(modern, for: ring))
    #expect(defaultBoard(modern, for: atraxa) == .main)
}
