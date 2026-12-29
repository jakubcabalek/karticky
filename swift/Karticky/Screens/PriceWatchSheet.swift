import KartickyCore
import KartickyUI
import SwiftUI

/// Hlídání ceny karty ze seznamu Chci: cílová cena podle Cardmarketu (uloží se v eurech jako v Expo
/// aplikaci; v poli v korunách, když je v Nastavení zapnutý přepočet), kontrola překlepů
/// (nesmysl se neuloží potichu, ukáže se chyba) a kde kartu koupit.
struct PriceWatchSheet: View {
    let entry: CardEntry
    @Environment(AppModel.self) private var model
    @Environment(\.priceDisplay) private var priceDisplay
    @Environment(PriceTracker.self) private var tracker: PriceTracker?
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool

    init(entry: CardEntry, rates: ExchangeRates? = nil) {
        self.entry = entry
        _text = State(initialValue: entry.targetPrice.map { targetFieldText($0, rates) } ?? "")
    }

    var body: some View {
        let input = targetFromField(text, rates)
        NavigationStack {
            Form {
                ScreenHeader("Hlídat cenu", lore: "Dám vědět, až zlevní", compact: true)
                    .kartickyHeaderRow()
                Section {
                    HStack(spacing: 14) {
                        ZoomableCardImage(card: entry.card, finish: entry.finish, width: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.card.printedName ?? entry.card.name)
                                .font(.cinzel(18, relativeTo: .headline))
                                .foregroundStyle(Color.kartickyHeading)
                            Text(verbatim: "\(entry.card.setName) · \(entry.finish == .foil ? "foil" : "obyčejná")")
                                .font(.footnote)
                                .foregroundStyle(Color.kartickyMuted)
                            HStack(spacing: 6) {
                                Text("Teď")
                                    .foregroundStyle(Color.kartickyMuted)
                                PriceText(entryPrice(entry, .eur), currency: .eur, showsChange: false)
                            }
                            .font(.subheadline)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if let points = tracker?.wishPoints(entry.key), points.count >= 2 {
                        priceTrend(points)
                    }
                }
                .kartickyRow()

                Section {
                    HStack {
                        TextField(rates == nil ? "např. 12,50" : "např. 250", text: $text)
                            .keyboardType(.decimalPad)
                            .focused($focused)
                            .monospacedDigit()
                        Text(verbatim: rates == nil ? "€" : "Kč").foregroundStyle(Color.kartickyMuted)
                    }
                    if entry.targetPrice != nil {
                        Button("Nehlídat cenu", role: .destructive) {
                            model.setTargetPrice(entry.key, to: nil)
                            dismiss()
                        }
                    }
                } header: {
                    Ornament("Cílová cena")
                } footer: {
                    footer(input)
                }
                .kartickyRow()

                ShopOffersSection(entry: entry)

                Section {
                    BoosterOddsSection(card: entry.card, compact: true)
                } header: {
                    Ornament("Vytáhnout z boosteru")
                }
                .kartickyRow()
            }
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle("Hlídat cenu")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uložit") { save(input) }
                        .disabled(input == .invalid)
                }
            }
        }
        .presentationDetents([.medium, .large])
        // Rozepsaná cena nezmizí omylem stažením listu, jen přes Zrušit.
        .interactiveDismissDisabled(text != (entry.targetPrice.map { targetFieldText($0, rates) } ?? ""))
        .onAppear {
            // Pole se předvyplní v korunách až s kurzem z prostředí (init ho ještě nezná).
            if let target = entry.targetPrice { text = targetFieldText(target, rates) }
        }
        .task {
            // Pole zaměřit až po dojetí listu: zaměření hned v onAppear přišlo o „Hotovo“ nad klávesnicí.
            guard entry.targetPrice == nil else { return }
            try? await Task.sleep(for: .milliseconds(450))
            focused = true
        }
    }

    /// Kurz pro pole cílové ceny: jen se zapnutým přepočtem na koruny.
    private var rates: ExchangeRates? { priceDisplay?.czkRates }

    private func shown(_ eur: Double) -> String {
        rates.map { formatCzk(toCzk(eur, .eur, $0)) } ?? formatPrice(eur, .eur)
    }

    /// Cena za posledních 30 dní (zapisuje se jednou denně při obnově cen) a nejnižší cena za tu dobu.
    private func priceTrend(_ points: [ValuePoint]) -> some View {
        let lowest = points.map(\.total).min() ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Cena za 30 dní").font(.footnote).foregroundStyle(Color.kartickyMuted)
                Spacer()
                Text("nejníž \(shown(lowest))").font(.footnote.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Color.kartickyPrice)
            }
            ValueSparkline(points: points).frame(height: 40)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Cena za 30 dní, nejníž \(shown(lowest))"))
    }

    @ViewBuilder private func footer(_ input: TargetPriceInput) -> some View {
        switch input {
        case .invalid:
            Label("Tohle nejde přečíst jako cenu. Napiš jen číslo, třeba 250.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.kartickyWarning)
        case .empty:
            Text("Bez cílové ceny se cena nehlídá.")
        case .value(let eur):
            let shown = rates.map { formatCzk(toCzk(eur, .eur, $0)) } ?? formatPrice(eur, .eur)
            Text("Dám vědět, až \(entry.card.name) bude stát \(shown) nebo méně. Ceny se kontrolují jednou denně podle Cardmarketu.")
        }
    }

    private func save(_ input: TargetPriceInput) {
        switch input {
        case .invalid: return
        case .empty: model.setTargetPrice(entry.key, to: nil)
        case .value(let eur):
            model.setTargetPrice(entry.key, to: eur)
            Task { await PriceNotifications.requestPermission() }
        }
        dismiss()
    }
}

/// Cílová cena (EUR) → text do pole: v celých korunách, bez kurzu v eurech („12,50“).
func targetFieldText(_ eur: Double, _ rates: ExchangeRates?) -> String {
    guard let rates else { return formatNumber(eur) }
    return String(format: "%.0f", toCzk(eur, .eur, rates).rounded())
}

/// Text z pole → cílová cena v EUR (pole je v korunách, když je kurz).
func targetFromField(_ text: String, _ rates: ExchangeRates?) -> TargetPriceInput {
    switch parseTargetPrice(text) {
    case .value(let amount):
        guard let rates else { return .value(amount) }
        let eur = amount / rates.eur
        // Pod setinu eura (0,24 Kč) by se uložila nula: to je překlep, ne cena.
        return eur >= 0.01 ? .value(eur) : .invalid
    case let other: return other
    }
}

#if DEBUG
#Preview("Hlídat cenu") {
    let tracker = PriceTracker.preview()
    return Text(verbatim: "")
        .sheet(isPresented: .constant(true)) {
            PriceWatchSheet(entry: Library.sample.wishlist.first ?? Library.sample.collection[0])
        }
        .environment(AppModel.preview())
        .environment(tracker)
        .environment(\.priceDisplay, PriceDisplay(czkRates: tracker.effectiveRates))
}
#endif
