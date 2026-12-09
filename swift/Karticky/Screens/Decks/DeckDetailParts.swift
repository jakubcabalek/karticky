import KartickyCore
import KartickyUI
import SwiftUI

/// Hodnota celého balíčku (velitel, balíček i sideboard) v EUR.
func deckValue(_ deck: Deck) -> Double {
    deckEntries(deck).reduce(0) { $0 + (entryPrice($1, .eur) ?? 0) * Double($1.quantity) }
}

/// Nejlepší známá cena karty v EUR (obyčejná, jinak foil).
func bestPrice(_ card: CardPrinting) -> Double? {
    card.prices.eur ?? card.prices.eurFoil
}

enum DeckSheet: Identifiable {
    case search, missing, hand, paste, edhrec, share
    case card(CardEntry)

    var id: String {
        switch self {
        case .search: "search"
        case .missing: "missing"
        case .hand: "hand"
        case .paste: "paste"
        case .edhrec: "edhrec"
        case .share: "share"
        case .card(let entry): "card-\(entry.key)"
        }
    }
}

/// Hlavička balíčku: přechod barev velitele, jeho karta, formát a barvy, jméno v Cinzelu.
struct DeckHeader: View {
    let deck: Deck
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let summary = DeckSummary(deck: deck, collection: model.library.collection)
        let colorNames = summary.colors.isEmpty
            ? ManaColor.colorless.czechName : summary.colors.map(\.czechName).joined(separator: " + ")
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        let gradientColors: [ManaColor] = summary.colors.count == 1
            ? [summary.colors[0], summary.colors[0]]
            : summary.colors.isEmpty ? [.colorless, .colorless] : summary.colors
        layout {
            if let commander = summary.commander {
                CardImage(commander)
                    .frame(width: 96)
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 6)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "\(summary.format) · \(colorNames) · \(deck.kind.label)")
                    .font(.caption.weight(.bold))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.kartickyLore)
                Text(verbatim: deck.name)
                    .font(.cinzel(26, relativeTo: .title))
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                if !deck.commander.isEmpty {
                    Text("Velitel: \(deck.commander.map { $0.card.printedName ?? $0.card.name }.joined(separator: " a "))")
                        .font(.lore(17))
                        .foregroundStyle(Color.kartickyLore)
                }
                ManaDots(colors: summary.colors, size: 14)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .background(alignment: .top) {
            LinearGradient(
                colors: gradientColors.map { $0.color.opacity(0.3) },
                startPoint: .leading, endPoint: .trailing
            )
            .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
            .padding(.horizontal, -20)
            .padding(.top, -60)
            .accessibilityHidden(true)
        }
    }
}

/// Dlaždice s velkým číslem v Cinzelu a popiskem pod ním.
struct StatTile<Detail: View>: View {
    let value: Text
    var tint: Color = .kartickyHeading
    @ViewBuilder let detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            value
                .font(.cinzel(20, relativeTo: .title3))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            detail
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.kartickyMuted)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 72, maxHeight: .infinity, alignment: .leading)
        .gildedPanel(cornerRadius: 14)
        .accessibilityElement(children: .combine)
    }
}

extension StatTile where Detail == Text {
    init(value: Text, label: Text, tint: Color = .kartickyHeading) {
        self.init(value: value, tint: tint) { label }
    }
}

/// Řádek karty v balíčku: malá karta, počet, jméno, mana a typ; žlutě kolik chybí ve sbírce.
struct DeckCardRow: View {
    let entry: CardEntry
    let owned: Int
    var isCommander = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let card = CardSummary(entry: entry)
        HStack(spacing: 12) {
            CardImage(card).frame(width: typeSize.isAccessibilitySize ? 56 : 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if !isCommander {
                        Text(verbatim: "\(entry.quantity)×")
                            .monospacedDigit()
                            .foregroundStyle(Color.kartickyAccent)
                    }
                    Text(card.name)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
                .font(.body.weight(.semibold))
                HStack(spacing: 8) {
                    if !card.manaCost.isEmpty { ManaDots(cost: card.manaCost, size: 12) }
                    if owned < entry.quantity {
                        Label {
                            Text(owned == 0 ? "nemáš" : "máš \(owned) z \(entry.quantity)")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.kartickyWarning)
                    }
                }
            }
            Spacer(minLength: 8)
            PriceText(card.price, currency: card.currency, showsChange: false)
                .font(.subheadline)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
