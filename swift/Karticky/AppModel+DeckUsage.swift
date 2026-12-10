import Foundation
import KartickyCore

/// Karta ve více balíčcích (KartickyCore/Library/DeckUsage.swift): kde je karta a co chybí,
/// aby měl každý balíček vlastní kusy.
extension AppModel {
    func deckUsage(of card: CardPrinting) -> [DeckUsage] {
        KartickyCore.deckUsage(library, card)
    }

    var deckConflicts: [DeckConflict] {
        KartickyCore.deckConflicts(library)
    }

    /// Doplní Chci tak, aby v něm karta byla aspoň `count`×.
    func wish(_ card: CardPrinting, atLeast count: Int) {
        let now = now
        change { $0 = wishAtLeast($0, card, count, now: now) }
    }

    /// Všechno, co chybí kvůli kolizím, do Chci.
    func wishConflictShortfall() {
        let now = now
        change { $0 = KartickyCore.wishConflictShortfall($0, now: now) }
    }
}

/// „Co koupit“ (KartickyCore/Library/ShoppingList.swift).
extension AppModel {
    var shoppingList: ShoppingList {
        KartickyCore.shoppingList(library)
    }

    /// Všechno z „Co koupit“ do Chci.
    func wishShoppingList() {
        let now = now
        change { $0 = KartickyCore.wishShoppingList($0, now: now) }
    }
}
