import KartickyCore
import KartickyUI
import SwiftUI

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
