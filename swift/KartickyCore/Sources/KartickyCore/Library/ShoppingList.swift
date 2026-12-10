import Foundation

// „Co koupit“: co chybí, aby šly postavit všechny balíčky najednou. Každá karta (jakýkoli printing)
// se počítá jednou: balíčky dohromady potřebují N kusů, ve sbírce je M, koupit N − M. Kusy ze sbírky
// se balíčkům přidělí nejdřív fyzickým („Mám doma“, karty v nich opravdu leží), pak online návrhům
// v pořadí knihovny; podle toho se ukáže, kterému balíčku co chybí. Základní země se nepočítají.

/// Karta, kterou je potřeba koupit.
public struct ShoppingItem: Hashable, Sendable, Identifiable {
    public var card: CardPrinting
    /// Kolik kusů koupit (všechny balíčky dohromady).
    public var missing: Int
    /// Kolik kusů už je v Chci.
    public var inWishlist: Int

    public var id: String { card.identity }
}

/// Co chybí jednomu balíčku po přidělení kusů ze sbírky.
public struct ShoppingGroup: Hashable, Sendable, Identifiable {
    public var deckId: String
    public var deckName: String
    public var kind: DeckKind
    public var items: [MissingCard]

    public var id: String { deckId }
    public var missing: Int { items.reduce(0) { $0 + $1.missing } }
}

public struct ShoppingList: Hashable, Sendable {
    /// Každá karta jednou, seřazené podle jména.
    public var items: [ShoppingItem]
    /// Po balíčcích (jen balíčky, kterým něco chybí), v pořadí přidělování.
    public var groups: [ShoppingGroup]

    public var totalMissing: Int { items.reduce(0) { $0 + $1.missing } }
    /// Kolik kusů ještě není v Chci.
    public var notInWishlist: Int { items.reduce(0) { $0 + max(0, $1.missing - $1.inWishlist) } }
}

public func shoppingList(_ library: Library) -> ShoppingList {
    var remaining = copiesByIdentity(library.collection)
    let wished = copiesByIdentity(library.wishlist)
    let ordered = library.decks.filter { $0.kind == .physical } + library.decks.filter { $0.kind != .physical }
    var groups: [ShoppingGroup] = []
    var totals: [String: (card: CardPrinting, missing: Int)] = [:]
    for deck in ordered {
        var needed: [String: (card: CardPrinting, count: Int)] = [:]
        var order: [String] = []
        for entry in deckEntries(deck) where !isBasicLand(entry.card) {
            let id = entry.card.identity
            if needed[id] == nil { order.append(id) }
            needed[id] = (needed[id]?.card ?? entry.card, (needed[id]?.count ?? 0) + entry.quantity)
        }
        var items: [MissingCard] = []
        for id in order {
            guard let item = needed[id] else { continue }
            let available = remaining[id, default: 0]
            let used = min(available, item.count)
            remaining[id] = available - used
            let missing = item.count - used
            guard missing > 0 else { continue }
            items.append(MissingCard(card: item.card, missing: missing))
            totals[id] = (totals[id]?.card ?? item.card, (totals[id]?.missing ?? 0) + missing)
        }
        if !items.isEmpty {
            groups.append(ShoppingGroup(deckId: deck.id, deckName: deck.name, kind: deck.kind, items: items))
        }
    }
    let items = totals.map { id, total in
        ShoppingItem(card: total.card, missing: total.missing, inWishlist: wished[id, default: 0])
    }
    .sorted { $0.card.name != $1.card.name ? $0.card.name < $1.card.name : $0.id < $1.id }
    return ShoppingList(items: items, groups: groups)
}

/// Všechno z „Co koupit“ do Chci (doplní jen to, co v Chci ještě chybí).
public func wishShoppingList(_ library: Library, now: String) -> Library {
    shoppingList(library).items.reduce(library) { result, item in
        wishAtLeast(result, item.card, item.missing, now: now)
    }
}
