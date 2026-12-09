import Foundation

// Lízání v tazích podle pravidel MTG: úvodní ruka 7 karet, v každém tahu jedna karta. Kdo ve hře dvou
// hráčů začíná, v prvním tahu nelíže; v Commanderu (hra více hráčů) líže v prvním tahu každý.

/// Lízá se v prvním tahu i hráči, který začíná (Commander je hra více hráčů).
public func drawsOnFirstTurn(_ format: DeckFormat) -> Bool { format == .commander }

/// Kolik karet z knihovny hráč uviděl po lízání v daném tahu (tah 0 = úvodní ruka).
public func cardsSeen(byTurn turn: Int, onThePlay: Bool, format: DeckFormat) -> Int {
    let skipped = onThePlay && !drawsOnFirstTurn(format) && turn >= 1 ? 1 : 0
    return 7 + max(0, turn) - skipped
}

/// Šance, že má hráč v daném tahu aspoň tolik zemí, kolik je tah (zem na každý tah, bez mulliganu).
public func landDropOdds(deck: Deck, turn: Int, onThePlay: Bool) -> Double {
    let library = deck.main.reduce(0) { $0 + $1.quantity }
    let lands = deck.main.filter { containsWord(frontType($0), "Land") }.reduce(0) { $0 + $1.quantity }
    let seen = cardsSeen(byTurn: turn, onThePlay: onThePlay, format: deck.deckFormat)
    guard library >= seen, turn >= 1 else { return 0 }
    return drawProbability(deckSize: library, successes: lands, hand: seen, in: turn...seen)
}
