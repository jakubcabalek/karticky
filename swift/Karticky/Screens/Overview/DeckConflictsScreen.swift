import KartickyCore
import KartickyUI
import SwiftUI

/// Kolize: karty ve dvou a více balíčcích, kterých máš míň kusů, než balíčky dohromady potřebují
/// (základní země se nepočítají). Ťuknutí na balíček ho otevře, chybějící kusy jdou do Chci.
struct DeckConflictsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var wished = 0

    var body: some View {
        let conflicts = model.deckConflicts
        let toWish = conflicts.reduce(0) { $0 + max(0, $1.shortfall - copiesOf(model.library.wishlist, $1.card)) }
        List {
            ScreenHeader("Kolize", lore: "Karty, o které se balíčky přetahují", compact: true)
                .kartickyHeaderRow()
            if conflicts.isEmpty {
                ContentUnavailableView(
                    "Žádné kolize", systemImage: "checkmark.seal",
                    description: Text("Každá karta, která je ve víc balíčcích, má ve sbírce dost kusů.")
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Tyhle karty potřebuje víc balíčků, než kolik jich máš. Přendávej je, nebo dokup, co chybí.")
                            .font(.subheadline)
                            .foregroundStyle(Color.kartickyLore)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            model.wishConflictShortfall()
                            wished += 1
                        } label: {
                            Label(toWish > 0 ? "Přidat \(toWish) do Chci" : "Všechno už je v Chci", systemImage: "star.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.gold)
                        .disabled(toWish == 0)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                }
                ForEach(conflicts) { conflict in
                    Section {
                        ForEach(conflict.decks) { usage in
                            NavigationLink(value: usage.deckId) {
                                HStack {
                                    Text(verbatim: usage.deckName)
                                    Spacer(minLength: 8)
                                    Text(verbatim: "\(usage.quantity)×").monospacedDigit().foregroundStyle(Color.kartickyMuted)
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                    } header: {
                        header(conflict)
                    }
                }
            }
        }
        .listStyle(.plain)
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Kolize")
        .sensoryFeedback(.success, trigger: wished)
    }

    private func header(_ conflict: DeckConflict) -> some View {
        let summary = CardSummary(
            entry: CardEntry(key: conflict.card.id, card: conflict.card, quantity: conflict.owned, finish: .nonfoil, addedAt: nil)
        )
        let inWishlist = copiesOf(model.library.wishlist, conflict.card)
        return HStack(spacing: 12) {
            CardImage(summary).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: conflict.card.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Text(verbatim: "máš \(conflict.owned)× z \(conflict.needed)×")
                    Text(verbatim: "chybí \(conflict.shortfall)×").foregroundStyle(Color.kartickyWarning)
                    if inWishlist > 0 {
                        Text(verbatim: "v Chci \(inWishlist)×").foregroundStyle(Color.kartickyPositive)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.kartickyLore)
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview {
    NavigationStack { DeckConflictsScreen() }.environment(AppModel.preview())
}
#endif
