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
                Section {
                    HStack(spacing: 14) {
                        CardImage(CardSummary(entry: entry)).frame(width: 64)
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
                .listRowBackground(Color.kartickyChip)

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
                    Text("Cílová cena")
                } footer: {
                    footer(input)
                }
                .listRowBackground(Color.kartickyChip)

                ShopOffersSection(entry: entry)
            }
            .scrollContentBackground(.hidden)
            .kartickyScreenBackground()
            .navigationTitle("Hlídat cenu")
            .navigationBarTitleDisplayMode(.inline)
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
        .onAppear {
            // Pole se předvyplní v korunách až s kurzem z prostředí (init ho ještě nezná).
            if let target = entry.targetPrice { text = targetFieldText(target, rates) }
            if entry.targetPrice == nil { focused = true }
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
    return String(Int(toCzk(eur, .eur, rates).rounded()))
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

/// „Kde koupit“: nahoře Cardmarket s cenou ze Scryfallu, pod ním české obchody. Obchody se
/// od 9. 12. 2026 nestahují (robots.txt, podmínky), functions/api/shop-prices vrací jen odkazy
/// na jejich hledání; až obchod dá feed, vrátí se i nabídky a nejlevnější se zvýrazní.
struct ShopOffersSection: View {
    let entry: CardEntry
    @Environment(PriceTracker.self) private var tracker: PriceTracker?
    /// `nil`: ještě se nenačítalo, ukáže se cache z trackeru (nebo načítání).
    @State private var loadedState: LoadState?

    enum LoadState {
        case loading, failed
        case loaded(ShopPrices)
    }

    var body: some View {
        if tracker != nil || entry.card.cardmarketURL != nil {
            Section {
                if let url = entry.card.cardmarketURL {
                    CardmarketRow(url: url, price: entryPrice(entry, .eur))
                }
                if let tracker {
                    switch loadedState ?? tracker.cachedShopPrices(for: entry.card.name).map(LoadState.loaded) ?? .loading {
                    case .loading:
                        HStack { ProgressView(); Text("Ptám se obchodů…").foregroundStyle(Color.kartickyMuted) }
                    case .failed:
                        Text("Obchody teď neodpovídají. Zkus to za chvíli.").foregroundStyle(Color.kartickyMuted)
                    case .loaded(let prices):
                        let best = cheapestOffer(prices.shops)
                        ForEach(prices.shops) { shop in
                            ShopRow(shop: shop, isCheapest: best?.shop.id == shop.id)
                        }
                    }
                }
            } header: {
                Text("Kde koupit")
            } footer: {
                footer
            }
            .listRowBackground(Color.kartickyChip)
            .task(id: entry.card.name) {
                guard let tracker else { return }
                do {
                    loadedState = .loaded(try await tracker.shopPrices(for: entry.card.name))
                } catch {
                    loadedState = .failed
                }
            }
        }
    }

    private var footer: Text {
        if case .loaded(let prices) = loadedState, prices.shops.contains(where: { !$0.offers.isEmpty }) {
            return Text("Ceny z webů obchodů, můžou být pár hodin staré. Rozhoduje cena v obchodě.")
        }
        return Text("Ceny si ověř přímo v obchodě.")
    }
}

/// Cardmarket: dnešní cena ze Scryfallu (v korunách podle kurzu), odkaz na kartu.
private struct CardmarketRow: View {
    let url: URL
    let price: Double?

    var body: some View {
        Link(destination: url) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Cardmarket").font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                    Text("Prodejci z celé EU, i z Česka").font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
                }
                Spacer(minLength: 8)
                PriceText(price, currency: .eur, showsChange: false)
                Image(systemName: "arrow.up.right").foregroundStyle(Color.kartickyMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ShopRow: View {
    let shop: ShopResult
    let isCheapest: Bool

    var body: some View {
        let offer = shop.offers.filter { $0.inStock }.min { $0.price < $1.price }
        let link = offer?.url ?? shop.searchUrl
        Group {
            if let link {
                Link(destination: link) { content(offer) }
            } else {
                content(offer)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func content(_ offer: ShopOffer?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: shop.name).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                Text(verbatim: detail(offer)).font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let offer {
                Text(verbatim: offer.currency.uppercased() == "CZK" ? formatCzk(offer.price) : "\(offer.price) \(offer.currency)")
                    .font(.body.weight(isCheapest ? .bold : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isCheapest ? Color.kartickyAccent : Color.kartickyPrice)
                if isCheapest {
                    Image(systemName: "crown.fill").foregroundStyle(Color.kartickyAccent).accessibilityLabel("nejlevnější")
                }
            } else {
                Image(systemName: "arrow.up.right").foregroundStyle(Color.kartickyMuted)
            }
        }
    }

    private func detail(_ offer: ShopOffer?) -> String {
        if let offer { return offer.title }
        switch shop.status {
        case .error: return String(localized: "Obchod neodpověděl, otevřít hledání")
        case .ok, .empty: return String(localized: "Nemají skladem, otevřít hledání")
        case .link: return String(localized: "Hledat v obchodě")
        }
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
