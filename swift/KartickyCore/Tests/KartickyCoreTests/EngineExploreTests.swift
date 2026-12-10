import Foundation
import Testing
@testable import KartickyCore

@Test func exploreEngine() {
    let all = OpponentDecks.all
    #expect(all.count > 100)
    let start = Date()
    let decks = all.map { EngineDeck($0.deck) }
    print("parse \(decks.count) decks: \(Date().timeIntervalSince(start)) s")
    var grades: [EngineSupport: Int] = [:]
    var seen = Set<String>()
    var unsupported: [String] = []
    for deck in decks {
        for card in deck.cards where !seen.contains(card.name) {
            seen.insert(card.name)
            grades[card.support, default: 0] += 1
            if card.support == .none { unsupported.append(card.name) }
        }
    }
    print("support: \(grades)")
    print("none sample: \(unsupported.prefix(40))")
    let game = EngineGame(decks: Array(decks.suffix(4)), seed: 7, log: true)
    let result = game.run()
    print((game.log ?? []).prefix(400).joined(separator: "\n"))
    print(result)
    let t = Date()
    let summary = simulatePod(hero: decks[100], field: decks, games: 200, seed: 1)
    print("200 games: \(Date().timeIntervalSince(t)) s; \(summary)")
}
