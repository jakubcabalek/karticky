import KartickyCore
import KartickyUI
import SwiftUI

// MARK: - Uložená volba

/// Volba zobrazení cen v UserDefaults (jen na zařízení, ne v účtu). Výchozí: euro z Cardmarketu
/// bez přepočtu na koruny (přání vlastníka 9. 12. 2026: měnu neřešit, koruny až na přání).
enum PriceSettings {
    static let currencyKey = "priceCurrency"
    static let inCzkKey = "pricesInCzk"

    /// Přepočítávat na koruny? Čte i obnova cen na pozadí pro oznámení.
    static var inCzk: Bool { UserDefaults.standard.bool(forKey: inCzkKey) }

    static func display(currency: PriceCurrency, inCzk: Bool, rates: ExchangeRates) -> PriceDisplay {
        PriceDisplay(currency: currency, czkRates: inCzk ? rates : nil)
    }
}

// MARK: - Obrazovka

/// Nastavení (z erbu „Profil“ ve Sbírce): účet a synchronizace, měna cen a přepočet na koruny podle ČNB,
/// import, export a záloha, O aplikaci.
struct SettingsScreen: View {
    @Environment(PriceTracker.self) private var tracker: PriceTracker?
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PriceSettings.currencyKey) private var currency = PriceCurrency.eur
    @AppStorage(PriceSettings.inCzkKey) private var inCzk = false

    var body: some View {
        NavigationStack {
            Form {
                ScreenHeader("Nastavení", lore: "Jak si Kartičky přeješ", compact: true)
                    .kartickyHeaderRow()

                AccountSection()

                Section {
                    // Řádky místo nabídky: při velkém písmu se nabídka zkracovala („Euro (…market)“).
                    Picker("Měna", selection: $currency) {
                        Text("Euro (Cardmarket)").tag(PriceCurrency.eur)
                        Text("Dolar (TCGplayer)").tag(PriceCurrency.usd)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Ornament("Měna cen")
                }
                .kartickyRow()

                Section {
                    Toggle("Přepočítat na koruny podle ČNB", isOn: $inCzk)
                        .tint(Color.kartickyAccent)
                } footer: {
                    Text(verbatim: footer)
                }
                .kartickyRow()

                Section {
                    NavigationLink {
                        ImportExportScreen()
                    } label: {
                        Label("Import, export a záloha", systemImage: "square.and.arrow.up.on.square")
                    }
                } header: {
                    Ornament("Data")
                }
                .kartickyRow()

                Section {
                    NavigationLink {
                        AboutScreen()
                    } label: {
                        Label("O aplikaci", systemImage: "info.circle")
                    }
                } footer: {
                    Text("Podpora, ochrana soukromí a odkud jsou data.")
                }
                .kartickyRow()

                if let takeover = ExpoTakeover.summary {
                    Section {
                        Text(verbatim: takeoverText(takeover))
                            .font(.footnote)
                            .foregroundStyle(Color.kartickyMuted)
                    } header: {
                        Ornament("Předchozí verze aplikace")
                    }
                    .kartickyRow()
                }
            }
            .scrollContentBackground(.hidden)
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle("Nastavení")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
        }
    }

    private func takeoverText(_ summary: ExpoTakeover.Summary) -> String {
        var parts = [
            "\(summary.cards) " + czechPlural(summary.cards, "karta", "karty", "karet") + " ve sbírce",
            "\(summary.wishes) v Chci",
            "\(summary.decks) " + czechPlural(summary.decks, "balíček", "balíčky", "balíčků")
        ]
        if summary.game { parts.append("rozehraná hra") }
        return "Převzato \(czechDate(summary.date)): " + parts.joined(separator: ", ") + "."
    }

    private var footer: String {
        let source = String(localized: "Ceny posílá Scryfall jednou denně.")
        guard let rates = tracker?.rates else {
            return source + " " + String(localized: "Kurz ČNB zatím nemám, počítá se s přibližným.")
        }
        let perUnit = currency == .eur ? rates.eur : rates.usd
        let rate = String(format: "%.3f", perUnit).replacingOccurrences(of: ".", with: ",")
        let symbol = currency == .eur ? "€" : "$"
        return source + " " + String(localized: "Kurz ČNB k \(czechDate(rates.date)): \(rate) Kč/\(symbol).")
    }
}

#if DEBUG
#Preview("Nastavení") {
    SettingsScreen().environment(PriceTracker.preview())
}
#endif
