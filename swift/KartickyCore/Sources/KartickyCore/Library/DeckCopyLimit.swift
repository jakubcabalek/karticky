import Foundation

// Kolik kusů jedné karty smí balíček mít: Commander 1 (singleton), ostatní formáty 4 (hlavní balíček
// i sideboard dohromady), casual bez omezení. Základní země a karty, které to o sobě říkají
// („A deck can have any number of cards named …“), omezení nemají. Kusy se počítají podle jména karty.

/// Nejvíc kusů karty v balíčku, nebo nil, když omezení není.
public func deckCopyLimit(_ format: DeckFormat, _ card: CardPrinting) -> Int? {
    let entry = CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil)
    if format == .casual || anyNumberAllowed(entry) { return nil }
    return format == .commander ? 1 : 4
}

/// Kolik kusů karty (podle jména) už balíček má, i s velitelem a sideboardem.
public func copiesInDeck(_ deck: Deck, _ card: CardPrinting) -> Int {
    let name = card.name.lowercased()
    return (deck.commander + deck.main + deck.sideboard)
        .filter { $0.card.name.lowercased() == name || ($0.card.oracleId != nil && $0.card.oracleId == card.oracleId) }
        .reduce(0) { $0 + $1.quantity }
}
