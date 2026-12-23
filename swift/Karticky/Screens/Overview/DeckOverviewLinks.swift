import KartickyCore
import KartickyUI
import SwiftUI

/// Kam se dá z Balíčků jít. Všechno přes jednu cestu, takže ťuknutí na záložku vrátí na seznam.
enum DeckRoute: Hashable {
    case deck(String)
    case shopping, conflicts, build
}

/// Přehledy přes všechny balíčky pod titulkem Balíčků, vedle sebe a bez posouvání: „Co koupit“
/// (co chybí na všechny balíčky), „Kolize“ (karta ve víc balíčcích, než kolik máš kusů)
/// a „Postavit ze sbírky“. Každý jen, když je co ukázat.
struct DeckOverviewLinks: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let shopping = model.shoppingList
        let conflicts = model.deckConflicts
        // Bez obsahu nic (ani prázdný řádek, ten by v Balíčcích přidal mezeru).
        let canBuild = !model.library.collection.isEmpty
        if !shopping.items.isEmpty || !conflicts.isEmpty || canBuild {
            ShortcutBar {
                if !shopping.items.isEmpty {
                    NavigationLink(value: DeckRoute.shopping) {
                        ShortcutLabel(title: "Co koupit", systemImage: "cart", count: shopping.totalMissing, tint: .kartickyPrice)
                    }
                    .accessibilityLabel(Text(verbatim: "Co koupit: na všechny balíčky chybí \(cardsWord(shopping.totalMissing))"))
                }
                if !conflicts.isEmpty {
                    NavigationLink(value: DeckRoute.conflicts) {
                        ShortcutLabel(
                            title: "Kolize", systemImage: "arrow.triangle.branch", count: conflicts.count, tint: .kartickyWarning
                        )
                    }
                    .accessibilityLabel(
                        Text(verbatim: "Kolize mezi balíčky: \(cardsWord(conflicts.count)) ve víc balíčcích, než máš kusů")
                    )
                }
                if canBuild {
                    NavigationLink(value: DeckRoute.build) {
                        ShortcutLabel(title: "Postavit ze sbírky", systemImage: "square.stack.3d.down.right")
                    }
                    .accessibilityLabel(Text(verbatim: "Co poskládám ze sbírky"))
                }
            }
            .buttonStyle(.plain)
        }
    }
}
