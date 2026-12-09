import KartickyCore
import KartickyUI
import SwiftUI

/// Přehledy přes všechny balíčky pod titulkem Balíčků: kolize (karta ve víc balíčcích, než kolik
/// máš kusů). Ukáže se jen, když je co ukázat.
struct DeckOverviewLinks: View {
    @Environment(AppModel.self) private var model
    @State private var showsConflicts = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let conflicts = model.deckConflicts
        if !conflicts.isEmpty {
            Button { showsConflicts = true } label: {
                HStack(spacing: 10) {
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "arrow.triangle.branch")
                            .foregroundStyle(Color.kartickyWarning)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Kolize mezi balíčky").font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                        Text(verbatim: conflictText(conflicts))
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
            .navigationDestination(isPresented: $showsConflicts) { DeckConflictsScreen() }
        }
    }

    private func conflictText(_ conflicts: [DeckConflict]) -> String {
        let missing = conflicts.reduce(0) { $0 + $1.shortfall }
        let cards = "\(conflicts.count) \(czechPlural(conflicts.count, "karta", "karty", "karet"))"
        return "\(cards) ve víc balíčcích, než máš kusů · chybí \(missing)×"
    }
}
