import KartickyCore
import KartickyUI
import SwiftUI

/// Co balíčku chybí ve sbírce, za kolik, a jedním ťuknutím do Chci (bez zdvojení toho, co v Chci už je).
struct MissingCardsSheet: View {
    let deckId: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var wished = 0

    var body: some View {
        let missing = model.missingCards(deckId)
        let total = missing.reduce(0.0) { $0 + (bestPrice($1.card) ?? 0) * Double($1.missing) }
        let unpriced = missing.filter { bestPrice($0.card) == nil }.count
        let toWish = missing.filter { $0.missing > copiesOf(model.library.wishlist, $0.card) }.count
        NavigationStack {
            List {
                ScreenHeader("Co chybí", lore: "Co ještě sehnat do balíčku", compact: true)
                    .kartickyHeaderRow(plain: true)
                if missing.isEmpty {
                    ContentUnavailableView(
                        "Máš všechno", systemImage: "checkmark.seal",
                        description: Text("Všechny karty balíčku jsou ve tvé sbírce.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Chybí \(missing.reduce(0) { $0 + $1.missing }) karet za")
                                    .foregroundStyle(Color.kartickyLore)
                                PriceText(total, showsChange: false)
                                    .font(.cinzel(20, relativeTo: .title3))
                            }
                            if unpriced > 0 {
                                Text("\(unpriced) karet nemá cenu, nejsou v součtu.")
                                    .font(.caption)
                                    .foregroundStyle(Color.kartickyMuted)
                            }
                            Button {
                                model.wishMissing(deckId)
                                wished += 1
                            } label: {
                                Label(toWish > 0 ? "Přidat \(toWish) do Chci" : "Všechno už je v Chci", systemImage: "star.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.gold)
                            .disabled(toWish == 0)
                        }
                        .padding(.vertical, 6)
                        .kartickySeparatorLeading()
                        .listRowBackground(Color.clear)
                    }
                    Section {
                        ForEach(missing, id: \.card.id) { item in
                            row(item).listRowBackground(Color.clear)
                        }
                    } footer: {
                        Text("Cena je nejlevnější známá v EUR ze Scryfallu. Data o kartách: Scryfall")
                    }
                }
            }
            .listStyle(.plain)
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Co chybí")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: wished)
        }
    }

    private func row(_ item: MissingCard) -> some View {
        let summary = CardSummary(
            entry: CardEntry(key: item.card.id, card: item.card, quantity: item.missing, finish: .nonfoil, addedAt: nil)
        )
        let inWishlist = copiesOf(model.library.wishlist, item.card)
        return HStack(spacing: 12) {
            ZoomableCardImage(card: item.card, width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(summary.name).font(.body.weight(.semibold)).lineLimit(2)
                HStack(spacing: 8) {
                    Text("chybí \(item.missing)×").foregroundStyle(Color.kartickyWarning)
                    if inWishlist > 0 {
                        Text("v Chci \(inWishlist)×").foregroundStyle(Color.kartickyPositive)
                    }
                }
                .font(.caption.weight(.semibold))
            }
            Spacer(minLength: 8)
            PriceText(bestPrice(item.card).map { $0 * Double(item.missing) }, showsChange: false)
                .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview { MissingCardsSheet(deckId: "atraxa").environment(AppModel.preview()) }
#endif
