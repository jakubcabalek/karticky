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
    return totalCards(deckEntries(deck).filter {
        $0.card.name.lowercased() == name || ($0.card.oracleId != nil && $0.card.oracleId == card.oracleId)
    })
}

/// Balíček už má plný počet kusů: další by ho udělal nelegálním.
public func deckIsFull(_ deck: Deck, for card: CardPrinting) -> Bool {
    deckCopyLimit(deck.deckFormat, card).map { copiesInDeck(deck, card) >= $0 } ?? false
}

/// Karta může být velitelem: legendární tvor, Background, nebo to o sobě říká.
public func canBeCommander(_ card: CardPrinting) -> Bool {
    let front = card.typeLine.components(separatedBy: " // ")[0]
    return (front.contains("Legendary") && front.contains("Creature"))
        || (card.oracleText ?? "").localizedCaseInsensitiveContains("can be your commander")
        || front.contains("Background")
}

/// Kam karta v balíčku patří, když se neřekne jinak: do Commanderu bez velitele jde
/// legendární tvor jako velitel, jinak vždy do hlavního balíčku.
public func defaultBoard(_ deck: Deck, for card: CardPrinting) -> DeckBoard {
    deck.deckFormat == .commander && deck.commander.isEmpty && canBeCommander(card) ? .commander : .main
}
