import KartickyCore
import KartickyUI
import SwiftUI

/// Přehledy přes všechny balíčky pod titulkem Balíčků, jako jeden řádek kapslí (posouvá se do strany),
/// ať balíčky začínají hned pod ním: „Co koupit“ (co chybí na všechny balíčky), „Kolize“ (karta
/// ve víc balíčcích, než kolik máš kusů) a „Postavit ze sbírky“. Každá kapsle jen, když je co ukázat.
struct DeckOverviewLinks: View {
    @Environment(AppModel.self) private var model
    @State private var showsConflicts = false
    @State private var showsShopping = false
    @State private var showsBuild = false

    var body: some View {
        let shopping = model.shoppingList
        let conflicts = model.deckConflicts
        // Bez obsahu nic (ani prázdný řádek, ten by v Balíčcích přidal mezeru).
        let canBuild = !model.library.collection.isEmpty
        if !shopping.items.isEmpty || !conflicts.isEmpty || canBuild {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if !shopping.items.isEmpty {
                        chip(
                            "Co koupit", count: shopping.totalMissing, systemImage: "cart", tint: Color.kartickyPrice
                        ) { showsShopping = true }
                        .accessibilityLabel(Text(verbatim: "Co koupit: na všechny balíčky chybí \(cardsWord(shopping.totalMissing))"))
                    }
                    if !conflicts.isEmpty {
                        chip(
                            "Kolize", count: conflicts.count, systemImage: "arrow.triangle.branch", tint: Color.kartickyWarning
                        ) { showsConflicts = true }
                        .accessibilityLabel(
                            Text(verbatim: "Kolize mezi balíčky: \(cardsWord(conflicts.count)) ve víc balíčcích, než máš kusů")
                        )
                    }
                    if canBuild {
                        chip(
                            "Postavit ze sbírky", count: nil, systemImage: "square.stack.3d.down.right", tint: Color.kartickyAccent
                        ) { showsBuild = true }
                        .accessibilityLabel(Text(verbatim: "Co poskládám ze sbírky"))
                    }
                }
            }
            .scrollClipDisabled()
            .navigationDestination(isPresented: $showsConflicts) { DeckConflictsScreen() }
            .navigationDestination(isPresented: $showsShopping) { ShoppingListScreen() }
            .navigationDestination(isPresented: $showsBuild) { BuildFromCollectionScreen() }
        }
    }

    private func chip(
        _ title: LocalizedStringKey, count: Int?, systemImage: String, tint: Color, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            KartickyChip(Text(title), leading: {
                Image(systemName: systemImage).foregroundStyle(tint).accessibilityHidden(true)
            }, badge: {
                if let count {
                    Text(verbatim: "\(count)").monospacedDigit().foregroundStyle(tint)
                }
            })
        }
        .buttonStyle(.plain)
    }
}
