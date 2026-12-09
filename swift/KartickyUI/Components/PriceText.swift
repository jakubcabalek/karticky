import KartickyCore
import SwiftUI

/// Kurz ČNB pro zobrazení cen v korunách. Nastavuje ho aplikace (PriceTracker);
/// v náhledech a testech je `nil` a ceny zůstanou v měně ze Scryfallu.
public extension EnvironmentValues {
    @Entry var exchangeRates: ExchangeRates?
}

/// Cena karty: světlé zlato, s pevnými číslicemi; když karta zlevnila nebo zdražila,
/// malá šipka s rozdílem. Formát stejný jako `formatPrice` v TypeScriptu, s kurzem
/// v prostředí (`exchangeRates`) v korunách („243 Kč“).
public struct PriceText: View {
    @Environment(\.exchangeRates) private var rates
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
        guard let rates else { return formatPrice(amount, currency) }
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
        PriceText(8.4, previous: 10).environment(\.exchangeRates, ExchangeRates(date: "2026-12-09", eur: 24.305, usd: 20.876))
    }
    .padding()
}
