import KartickyCore
import KartickyUI
import SwiftUI

/// Co koupit: karty, které chybí, aby šly postavit všechny balíčky najednou (každá karta jednou,
/// sbírka odečtená, základní země ne). Celková cena, po balíčcích nebo jako jeden seznam, vše do Chci
/// jedním ťuknutím a u každé karty „Kde koupit“.
struct ShoppingListScreen: View {
    @Environment(AppModel.self) private var model
    @State private var byDeck = true
    @State private var shopping: CardEntry?
    @State private var wished = 0

    var body: some View {
        let list = model.shoppingList
        List {
            ScreenHeader("Co koupit", lore: "Co ti chybí do všech balíčků", compact: true)
                .kartickyHeaderRow(plain: true)
            if list.items.isEmpty {
                ContentUnavailableView(
                    "Nic nechybí", systemImage: "checkmark.seal",
                    description: Text("Na všechny balíčky máš karty ve sbírce.")
                )
                .listRowBackground(Color.clear)
            } else {
                Section { summary(list).listRowBackground(Color.clear) }
                if byDeck {
                    ForEach(list.groups) { group in
                        Section {
                            ForEach(group.items, id: \.card.id) { item in
                                row(item.card, missing: item.missing, inWishlist: nil)
                            }
                        } header: {
                            Ornament(verbatim: "\(group.deckName) · chybí \(group.missing)")
                        }
                    }
                } else {
                    Section {
                        ForEach(list.items) { item in
                            row(item.card, missing: item.missing, inWishlist: item.inWishlist)
                        }
                    }
                }
                Section {} footer: {
                    Text("Cena je nejlevnější známá ze Scryfallu. Ťukni na kartu pro odkazy do obchodů. Data o kartách: Scryfall")
                }
            }
        }
        .listStyle(.plain)
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Co koupit")
        .sensoryFeedback(.success, trigger: wished)
        .sheet(item: $shopping) { entry in
            NavigationStack {
                List {
                    ScreenHeader(verbatim: entry.card.printedName ?? entry.card.name, compact: true)
                        .kartickyHeaderRow()
                    ShopOffersSection(entry: entry)
                }
                    .kartickyList()
                    .kartickyNavigationTitle(verbatim: entry.card.printedName ?? entry.card.name)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { shopping = nil } }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func summary(_ list: ShoppingList) -> some View {
        let total = list.items.reduce(0.0) { $0 + (bestPrice($1.card) ?? 0) * Double($1.missing) }
        let unpriced = list.items.filter { bestPrice($0.card) == nil }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Chybí \(cardsWord(list.totalMissing)) za")
                    .foregroundStyle(Color.kartickyLore)
                PriceText(total, showsChange: false)
                    .font(.cinzel(20, relativeTo: .title3))
            }
            if unpriced > 0 {
                Text(verbatim: "\(cardsWord(unpriced)) bez ceny, nejsou v součtu.")
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
            }
            Button {
                model.wishShoppingList()
                wished += 1
            } label: {
                Label(
                    list.notInWishlist > 0 ? "Přidat vše do Chci (\(list.notInWishlist))" : "Všechno už je v Chci",
                    systemImage: "star.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.gold)
            .disabled(list.notInWishlist == 0)
            KartickySegmented(selection: $byDeck, options: [(true, "Po balíčcích"), (false, "Jeden seznam")])
                .accessibilityLabel("Zobrazit")
        }
        .padding(.vertical, 6)
        .kartickySeparatorLeading()
    }

    private func row(_ card: CardPrinting, missing: Int, inWishlist: Int?) -> some View {
        let entry = CardEntry(key: card.id, card: card, quantity: missing, finish: .nonfoil, addedAt: nil)
        let summary = CardSummary(entry: entry)
        return Button { shopping = entry } label: {
            HStack(spacing: 12) {
                CardImage(summary).frame(width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.name).font(.body.weight(.semibold)).lineLimit(2).foregroundStyle(Color.kartickyHeading)
                    HStack(spacing: 8) {
                        Text(verbatim: "koupit \(missing)×").foregroundStyle(Color.kartickyWarning)
                        if let inWishlist, inWishlist > 0 {
                            Text(verbatim: "v Chci \(inWishlist)×").foregroundStyle(Color.kartickyPositive)
                        }
                    }
                    .font(.caption.weight(.semibold))
                }
                Spacer(minLength: 8)
                PriceText(bestPrice(card).map { $0 * Double(missing) }, showsChange: false)
                    .font(.subheadline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ukáže, kde kartu koupit.")
    }
}

#if DEBUG
#Preview {
    NavigationStack { ShoppingListScreen() }.environment(AppModel.preview())
}
#endif
