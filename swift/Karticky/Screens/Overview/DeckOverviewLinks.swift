import KartickyCore
import KartickyUI
import SwiftUI

/// Přehledy přes všechny balíčky pod titulkem Balíčků: „Co koupit“ (co chybí na všechny balíčky)
/// a kolize (karta ve víc balíčcích, než kolik máš kusů). Každý řádek jen, když je co ukázat.
struct DeckOverviewLinks: View {
    @Environment(AppModel.self) private var model
    @State private var showsConflicts = false
    @State private var showsShopping = false
    @State private var showsBuild = false

    var body: some View {
        let shopping = model.shoppingList
        let conflicts = model.deckConflicts
        // Bez obsahu nic (ani prázdný VStack, ten by v Balíčcích přidal mezeru).
        let canBuild = !model.library.collection.isEmpty
        if !shopping.items.isEmpty || !conflicts.isEmpty || canBuild {
            VStack(spacing: 8) {
                if !shopping.items.isEmpty {
                    OverviewRow(
                        title: "Co koupit", detail: shoppingText(shopping), systemImage: "cart", tint: Color.kartickyPrice
                    ) { showsShopping = true }
                }
                if !conflicts.isEmpty {
                    OverviewRow(
                        title: "Kolize mezi balíčky", detail: conflictText(conflicts), systemImage: "arrow.triangle.branch",
                        tint: Color.kartickyWarning
                    ) { showsConflicts = true }
                }
                if canBuild {
                    OverviewRow(
                        title: "Co poskládám ze sbírky", detail: String(localized: "Balíčky z karet, které máš"),
                        systemImage: "square.stack.3d.down.right", tint: Color.kartickyAccent
                    ) { showsBuild = true }
                }
            }
            .navigationDestination(isPresented: $showsConflicts) { DeckConflictsScreen() }
            .navigationDestination(isPresented: $showsShopping) { ShoppingListScreen() }
            .navigationDestination(isPresented: $showsBuild) { BuildFromCollectionScreen() }
        }
    }

    private func shoppingText(_ list: ShoppingList) -> String {
        "Na všechny balíčky chybí \(cardsWord(list.totalMissing))"
    }

    private func conflictText(_ conflicts: [DeckConflict]) -> String {
        let missing = conflicts.reduce(0) { $0 + $1.shortfall }
        return "\(cardsWord(conflicts.count)) ve víc balíčcích, než máš kusů · chybí \(missing)×"
    }
}

/// Řádek přehledu: ikona, název, jeden řádek podrobností a šipka.
private struct OverviewRow: View {
    let title: LocalizedStringKey
    let detail: String
    let systemImage: String
    let tint: Color
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: systemImage)
                        .foregroundStyle(tint)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(Color.kartickyLore)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Color.kartickyMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.kartickyChip))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.kartickyGoldLine))
        }
        .buttonStyle(.plain)
    }
}
