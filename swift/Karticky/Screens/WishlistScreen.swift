import KartickyCore
import KartickyUI
import SwiftUI

/// Seznam „Chci“ (dřívější Wishlist) s hlídáním ceny, otevírá se z kapsle ve Sbírce.
/// Nahoře karty, které stojí cílovou cenu nebo méně (`priceAlerts`).
/// Swipe doleva smaže, doprava „Mám ji“ (přesun do sbírky), ťuknutí otevře hlídání ceny
/// (cílová cena z Cardmarketu, kde koupit).
struct WishlistScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appLinks) private var links
    @State private var editing: CardEntry?

    var body: some View {
        let wishlist = model.library.wishlist
        let alerts = Set(priceAlerts(wishlist).map(\.entry.key))
        List {
            ScreenHeader("Chci", lore: "Karty, po kterých toužíš", compact: true)
                .kartickyHeaderRow()
            // Řádek seznamu, ne vrstva přes něj: při velkém písmu se dá odrolovat až k tlačítku.
            if wishlist.isEmpty {
                ContentUnavailableView {
                    Label("Seznam Chci je prázdný", systemImage: "star")
                } description: {
                    Text("Najdi kartu a dej u ní Chci. Tady pak hlídáme její cenu.")
                } actions: {
                    // V řádku seznamu by Label převzal styl seznamu a tlačítko by se smrsklo na ikonu.
                    Button("Najít kartu", systemImage: "magnifyingglass") { links.search() }
                        .labelStyle(.titleAndIcon)
                        .buttonStyle(.gold)
                        .fixedSize()
                }
                .foregroundStyle(Color.kartickyLore)
                .padding(.top, 24)
                .kartickyHeaderRow()
            }
            if !alerts.isEmpty {
                Section {
                    ForEach(wishlist.filter { alerts.contains($0.key) }) { row($0, dropped: true) }
                } header: {
                    Ornament("Zlevnilo")
                }
            }
            Section {
                ForEach(wishlist.filter { !alerts.contains($0.key) }) { row($0, dropped: false) }
            } header: {
                if !alerts.isEmpty { Ornament("Ostatní") }
            }
        }
        .kartickyList()
        .kartickyNavigationTitle("Chci")
        .toolbar {
            if !wishlist.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Najít kartu", systemImage: "plus") { links.search() }
                }
            }
        }
        .task { await BoosterOddsModel.shared.load() }
        .sheet(item: $editing) { entry in
            PriceWatchSheet(entry: entry)
        }
    }

    private func row(_ entry: CardEntry, dropped: Bool) -> some View {
        Button {
            editing = entry
        } label: {
            WishlistRow(entry: entry, dropped: dropped)
        }
        .buttonStyle(.plain)
        .kartickyRow()
        .swipeActions(edge: .trailing) {
            Button("Smazat", systemImage: "trash", role: .destructive) { model.removeWithUndo(entry, from: .wishlist, links: links) }
        }
        .swipeActions(edge: .leading) {
            Button("Mám ji", systemImage: "checkmark") {
                model.markAcquired(entry.key)
                links.added(entry.card, to: .collection, finish: entry.finish)
            }
            .tint(Color.kartickyPositive)
        }
    }
}

/// 12.5 → „12,50“ do pole pro úpravu.
func formatNumber(_ value: Double) -> String {
    String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
}

struct WishlistRow: View {
    let entry: CardEntry
    var dropped = false
    /// Z jakého boosteru karta nejspíš padne (edice za poslední tři roky), z `BoosterOddsModel`.
    private var boosterHighlight: BoosterChance? {
        BoosterOdds.highlight(BoosterOddsModel.shared.chances(for: entry.card), today: String(isoString(Date()).prefix(10)))
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.priceDisplay) private var priceDisplay

    /// Cílová cena je vždy z Cardmarketu (EUR), v Kč jen se zapnutým přepočtem.
    private func targetText(_ target: Double) -> String {
        PriceDisplay(currency: .eur, czkRates: priceDisplay?.czkRates).format(target)
    }

    var body: some View {
        let card = CardSummary(entry: entry, currency: priceDisplay?.currency ?? .eur)
        // Při velkém písmu pod sebou, ať se název ani cena nelámou po písmenech.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                CardImage(card).frame(width: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.name).font(.body.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    HStack(spacing: 6) {
                        ManaDots(cost: card.manaCost, size: 13)
                        Text(card.setCode).font(.caption).foregroundStyle(Color.kartickyMuted)
                        if entry.quantity > 1 {
                            Text("\(entry.quantity)×").font(.caption).foregroundStyle(Color.kartickyMuted)
                        }
                    }
                    if let booster = boosterHighlight {
                        Label {
                            let odds = BoosterOdds.oneIn(booster.chance) ?? BoosterOdds.percent(booster.chance)
                            Text(verbatim: "\(booster.set) \(booster.boosterLabel) · \(odds)")
                        } icon: {
                            Image(systemName: "shippingbox")
                        }
                        .font(.caption2)
                        .foregroundStyle(Color.kartickyMuted)
                        .lineLimit(1)
                    }
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                PriceText(card.price, currency: card.currency, showsChange: false)
                if let target = entry.targetPrice {
                    HStack(spacing: 3) {
                        Image(systemName: dropped ? "arrow.down" : "bell")
                        Text("cíl \(targetText(target))")
                    }
                        .font(.caption2)
                        .foregroundStyle(dropped ? Color.kartickyPositive : Color.kartickyMuted)
                        .monospacedDigit()
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Chci") { NavigationStack { WishlistScreen() }.environment(AppModel.preview()) }
#Preview("Prázdný") { NavigationStack { WishlistScreen() }.environment(AppModel.preview(.init())) }
#endif
