import KartickyCore
import KartickyUI
import SwiftUI

// Části Sbírky, které používají i Šanony, Edice a Hodnota pokladu.

/// Nadpis sekce (Seznamy, Naposledy přidané).
struct SectionTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.cinzel(18, relativeTo: .title3))
            .foregroundStyle(Color.kartickyHeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Karta „Hodnota pokladu“ (docs/redesign/Main.dc.html): počet karet, hodnota ve zvolené měně
/// (s přepočtem v Kč podle kurzu ČNB), změna za týden (jen pohyb cen, ne nově přidané karty)
/// a graf za 30 dní. Bez trackeru (náhledy komponent) jen hodnota.
struct TreasureCard: View {
    let collection: [CardEntry]
    /// Změna za týden a graf jsou za celou sbírku; v šanonu se neukazují.
    var showsHistory = true
    @Environment(PriceTracker.self) private var tracker: PriceTracker?
    @Environment(\.priceDisplay) private var priceDisplay

    private var display: PriceDisplay { priceDisplay ?? PriceDisplay() }

    var body: some View {
        let value = listValue(collection, display.currency)
        let change = showsHistory ? tracker?.weeklyChange(collection, currency: display.currency) : nil
        let points = showsHistory ? tracker?.points(days: 30, currency: display.currency) ?? [] : []
        GildedPanel(double: true, padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Ornament(verbatim: "Hodnota pokladu · \(cardCount(totalCards(collection)))")
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        total(value.total)
                        if let change { ChangeLabel(change: change) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        total(value.total)
                        if let change { ChangeLabel(change: change) }
                    }
                }
                if points.count >= 2 {
                    ValueSparkline(points: points)
                        .frame(height: 46)
                        .accessibilityLabel(Text(trendLabel(points)))
                }
                if value.unpriced > 0 {
                    Text("\(value.unpriced) bez ceny")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(tracker == nil ? Text(verbatim: "") : Text("Otevře vývoj hodnoty a pohyby cen"))
    }

    private func total(_ amount: Double) -> some View {
        TreasureAmount(display.format(amount), size: 32)
    }
}

/// „+1 240 Kč za týden“ (zeleně, když hodnota roste).
struct ChangeLabel: View {
    let change: ValueChange
    @Environment(\.priceDisplay) private var display

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: amount)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(verbatim: periodText(days: change.days))
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
        }
        .lineLimit(1)
    }

    private var color: Color {
        switch changeDirection(change.change) {
        case 1: .kartickyPositive
        case -1: .kartickyWarning
        default: .kartickyMuted
        }
    }

    private var amount: String {
        (display ?? PriceDisplay()).formatChange(change.change)
    }
}

/// „Vývoj hodnoty za 30 dní, roste“ pro VoiceOver.
func trendLabel(_ points: [ValuePoint]) -> String {
    guard let first = points.first?.total, let last = points.last?.total else { return "" }
    let direction = last > first * 1.01 ? "roste" : last < first * 0.99 ? "klesá" : "drží se"
    return String(localized: "Vývoj hodnoty za 30 dní, \(direction)")
}

/// Karta v mřížce: obrázek (fólie se leskne, cizí jazyk má štítek), název, počet a foil, cena.
struct CardTile: View {
    let card: CardSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            CardImage(card)
                .foilShine(card.foil)
                .shadow(color: .black.opacity(0.45), radius: 8, y: 5)
                .overlay(alignment: .bottom) {
                    if card.language != "en" {
                        LanguageBadge(card.language).offset(y: 6)
                    }
                }
            Text(card.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .padding(.top, card.language != "en" ? 4 : 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    meta
                    Spacer(minLength: 0)
                    price
                }
                VStack(alignment: .leading, spacing: 2) {
                    meta
                    price
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var meta: some View {
        Text(verbatim: "\(card.quantity)×\(card.foil ? " · foil" : "")")
            .font(.caption2)
            .foregroundStyle(Color.kartickyMuted)
            .lineLimit(1)
    }

    private var price: some View {
        PriceText(card.price, currency: card.currency, showsChange: false)
            .font(.caption2)
    }
}

/// „1 karta“, „3 karty“, „5 karet“.
func cardCount(_ count: Int) -> String {
    switch count {
    case 1: "1 karta"
    case 2...4: "\(count) karty"
    default: "\(count) karet"
    }
}

/// „1 zlevnila“, „3 zlevnily“, „5 zlevnilo“.
func droppedLabel(_ count: Int) -> String {
    switch count {
    case 1: "1 zlevnila"
    case 2...4: "\(count) zlevnily"
    default: "\(count) zlevnilo"
    }
}
