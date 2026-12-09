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
