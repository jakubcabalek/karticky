import KartickyCore
import SwiftUI

/// Jak ukazovat ceny: v jaké měně ze Scryfallu (euro z Cardmarketu, nebo dolar z TCGplayeru)
/// a jestli je přepočítat na koruny podle ČNB (volba v Nastavení, výchozí ne).
public struct PriceDisplay: Hashable, Sendable {
    public var currency: PriceCurrency
    /// Kurz ČNB, jen když si uživatel zapnul „Přepočítat na koruny“.
    public var czkRates: ExchangeRates?

    public init(currency: PriceCurrency = .eur, czkRates: ExchangeRates? = nil) {
        self.currency = currency
        self.czkRates = czkRates
    }

    /// Částka v `currency` → „12,50 €“, „12,50 $“ nebo s kurzem „304 Kč“.
    public func format(_ amount: Double) -> String {
        guard let czkRates else { return formatPrice(amount, currency) }
        return formatCzk(toCzk(amount, currency, czkRates))
    }

    /// Změna se znaménkem: „+1,20 €“, „−85 Kč“ (typografické minus).
    public func formatChange(_ amount: Double) -> String {
        if let czkRates { return formatCzkChange(toCzk(amount, currency, czkRates)) }
        return (amount < 0 ? "\u{2212}" : "+") + formatPrice(abs(amount), currency)
    }

    /// Částka v `currency` → hodnota na ose grafu (v korunách, když se přepočítává).
    public func amount(_ value: Double) -> Double {
        czkRates.map { toCzk(value, currency, $0) } ?? value
    }

    /// Hodnota z osy grafu (už v cílové měně) → text.
    public func formatAxis(_ value: Double) -> String {
        czkRates == nil ? formatPrice(value, currency) : formatCzk(value)
    }

    /// Kde se cena bere.
    public var source: String {
        currency == .eur ? "Cardmarket" : "TCGplayer"
    }
}

/// Volba zobrazení cen. Nastavuje ji aplikace; v náhledech a testech je `nil`
/// a ceny se ukazují jako dřív: v měně ze Scryfallu, bez přepočtu.
public extension EnvironmentValues {
    @Entry var priceDisplay: PriceDisplay?
}

/// Cena karty: hlavní barva textu, polotučně, s pevnými číslicemi; když karta zlevnila nebo zdražila,
/// malá šipka s rozdílem. Formát stejný jako `formatPrice` v TypeScriptu, s kurzem
/// v prostředí (`priceDisplay.czkRates`) v korunách („243 Kč“). Částka je v `currency`.
public struct PriceText: View {
    @Environment(\.priceDisplay) private var display
    private let value: Double?
    private let previous: Double?
    private let currency: PriceCurrency
    private let showsChange: Bool

    public init(_ value: Double?, currency: PriceCurrency = .eur, previous: Double? = nil, showsChange: Bool = true) {
        self.value = value
        self.previous = previous
        self.currency = currency
        self.showsChange = showsChange
    }

    public var body: some View {
        HStack(spacing: 4) {
            Text(value.map(format) ?? "–")
                .foregroundStyle(value == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.kartickyPrice))
                .fontWeight(.semibold)
                .lineLimit(1)
                .fixedSize()
            if showsChange, let change {
                Label(format(abs(change)), systemImage: change < 0 ? "arrow.down" : "arrow.up")
                    .labelStyle(.titleAndIcon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(change < 0 ? Color.kartickyPositive : .secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func format(_ amount: Double) -> String {
        guard let rates = display?.czkRates else { return formatPrice(amount, currency) }
        return formatCzk(toCzk(amount, currency, rates))
    }

    private var change: Double? {
        guard let value, let previous else { return nil }
        let difference = value - previous
        return abs(difference) >= 0.005 ? difference : nil
    }
}

#Preview("PriceText") {
    VStack(alignment: .leading, spacing: 8) {
        PriceText(1234.5)
        PriceText(8.4, previous: 10)
        PriceText(12, currency: .usd, previous: 9.99)
        PriceText(nil)
        PriceText(8.4, previous: 10).environment(
            \.priceDisplay, PriceDisplay(czkRates: ExchangeRates(date: "2026-12-09", eur: 24.305, usd: 20.876))
        )
    }
    .padding()
}
