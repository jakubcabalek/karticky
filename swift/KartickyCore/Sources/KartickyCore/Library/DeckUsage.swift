import Foundation

// Karta ve více balíčcích: ve kterých balíčcích karta je a kde jich balíčky dohromady
// potřebují víc, než kolik kusů je ve sbírce („Kolize“). Karta = jakýkoli printing a
// provedení (`identity`), stejně jako u `missingForDeck`.

/// Jeden balíček, který kartu používá.
public struct DeckUsage: Hashable, Sendable, Identifiable {
    public var deckId: String
    public var deckName: String
    public var kind: DeckKind
    /// Kusy v balíčku (velitel, main i sideboard dohromady).
    public var quantity: Int

    public var id: String { deckId }
}

/// Balíčky s touto kartou v pořadí, v jakém jsou v knihovně.
public func deckUsage(_ library: Library, _ card: CardPrinting) -> [DeckUsage] {
    library.decks.compactMap { deck in
        let quantity = copiesOf(deckEntries(deck), card)
        guard quantity > 0 else { return nil }
        return DeckUsage(deckId: deck.id, deckName: deck.name, kind: deck.kind, quantity: quantity)
    }
}

/// Karta, kterou balíčky potřebují víckrát, než kolik je jí ve sbírce.
public struct DeckConflict: Hashable, Sendable, Identifiable {
    public var card: CardPrinting
    public var decks: [DeckUsage]
    /// Kusy ve sbírce (jakýkoli printing).
    public var owned: Int

    public var id: String { card.identity }
    /// Kolik kusů potřebují balíčky dohromady.
    public var needed: Int { decks.reduce(0) { $0 + $1.quantity } }
    /// Kolik kusů chybí, aby měl každý balíček vlastní.
    public var shortfall: Int { max(0, needed - owned) }
}

/// Karty ve dvou a více balíčcích, kterých je ve sbírce míň, než balíčky dohromady potřebují.
/// Seřazené podle počtu chybějících kusů, pak podle jména. Základní země vynechá.
public func deckConflicts(_ library: Library) -> [DeckConflict] {
    var order: [String] = []
    var cards: [String: CardPrinting] = [:]
    var usage: [String: [DeckUsage]] = [:]
    for deck in library.decks {
        var counts: [String: Int] = [:]
        var deckOrder: [String] = []
        for entry in deckEntries(deck) where !isBasicLand(entry.card) {
            let id = entry.card.identity
            if counts[id] == nil {
                deckOrder.append(id)
                if cards[id] == nil {
                    cards[id] = entry.card
                    order.append(id)
                }
            }
            counts[id, default: 0] += entry.quantity
        }
        for id in deckOrder {
            usage[id, default: []].append(
                DeckUsage(deckId: deck.id, deckName: deck.name, kind: deck.kind, quantity: counts[id] ?? 0)
            )
        }
    }
    let owned = copiesByIdentity(library.collection)
    let conflicts = order.compactMap { id -> DeckConflict? in
        guard let card = cards[id], let decks = usage[id], decks.count > 1 else { return nil }
        let conflict = DeckConflict(card: card, decks: decks, owned: owned[id, default: 0])
        return conflict.shortfall > 0 ? conflict : nil
    }
    return conflicts.sorted { lhs, rhs in
        lhs.shortfall != rhs.shortfall ? lhs.shortfall > rhs.shortfall : lhs.card.name < rhs.card.name
    }
}

/// Kolik kusů karty chybí, aby měl každý balíček s ní vlastní kusy (balíčky dohromady − sbírka).
public func deckShortfall(_ library: Library, _ card: CardPrinting) -> Int {
    let needed = deckUsage(library, card).reduce(0) { $0 + $1.quantity }
    return max(0, needed - copiesOf(library.collection, card))
}

/// Doplní Chci tak, aby v něm karta (jakýkoli printing) byla aspoň `count`×. Nic nezdvojí.
public func wishAtLeast(_ library: Library, _ card: CardPrinting, _ count: Int, now: String) -> Library {
    let toAdd = count - copiesOf(library.wishlist, card)
    guard toAdd > 0 else { return library }
    var result = library
    result.wishlist = addCard(result.wishlist, card, quantity: toAdd, now: now)
    return result
}

/// Dá do Chci, co chybí kvůli kolizím, bez zdvojení toho, co už v Chci je.
public func wishConflictShortfall(_ library: Library, now: String) -> Library {
    deckConflicts(library).reduce(library) { result, conflict in
        wishAtLeast(result, conflict.card, conflict.shortfall, now: now)
    }
}
