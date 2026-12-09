import Foundation
import Testing
@testable import KartickyCore

private func cards(_ id: String, type: String, quantity: Int) -> CardEntry {
    CardEntry(
        key: "\(id):nonfoil",
        card: CardPrinting(json: ["id": .string(id), "name": .string(id), "typeLine": .string(type)]),
        quantity: quantity, finish: .nonfoil, addedAt: nil
    )
}

private func deck(_ format: String, lands: Int, spells: Int) -> Deck {
    Deck(
        id: "d", name: "D", format: format,
        main: [cards("island", type: "Basic Land — Island", quantity: lands), cards("bolt", type: "Instant", quantity: spells)],
        createdAt: "", updatedAt: ""
    )
}

@Test func cardsSeenFollowTheDrawRules() {
    // Ve hře dvou hráčů začínající v prvním tahu nelíže.
    #expect(cardsSeen(byTurn: 0, onThePlay: true, format: .modern) == 7)
    #expect(cardsSeen(byTurn: 1, onThePlay: true, format: .modern) == 7)
    #expect(cardsSeen(byTurn: 3, onThePlay: true, format: .modern) == 9)
    #expect(cardsSeen(byTurn: 3, onThePlay: false, format: .modern) == 10)
    // Commander je hra více hráčů: líže každý i v prvním tahu.
    #expect(cardsSeen(byTurn: 1, onThePlay: true, format: .commander) == 8)
    #expect(cardsSeen(byTurn: 3, onThePlay: true, format: .commander) == 10)
}

@Test func landDropOdds() {
    let modern = deck("modern", lands: 24, spells: 36)
    let play = KartickyCore.landDropOdds(deck: modern, turn: 3, onThePlay: true)
    let draw = KartickyCore.landDropOdds(deck: modern, turn: 3, onThePlay: false)
    // Aspoň 3 země v 9 kartách z 60 s 24 zeměmi ≈ 76 %; o kartu víc na draw je víc.
    #expect(abs(play - drawProbability(deckSize: 60, successes: 24, hand: 9, in: 3...9)) < 1e-12)
    #expect(play > 0.7 && play < 0.8)
    #expect(draw > play)
    #expect(KartickyCore.landDropOdds(deck: deck("modern", lands: 60, spells: 0), turn: 4, onThePlay: true) > 0.999_999)
    #expect(KartickyCore.landDropOdds(deck: deck("modern", lands: 0, spells: 60), turn: 3, onThePlay: true) == 0)
    // Malý balíček, ze kterého se tolik karet líznout nedá.
    #expect(KartickyCore.landDropOdds(deck: deck("casual", lands: 3, spells: 3), turn: 3, onThePlay: true) == 0)
    let commander = deck("commander", lands: 37, spells: 62)
    #expect(KartickyCore.landDropOdds(deck: commander, turn: 3, onThePlay: true)
        == KartickyCore.landDropOdds(deck: commander, turn: 3, onThePlay: false))
}
