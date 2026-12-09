import Foundation
import KartickyCore
import Observation

/// Sledování ceny sbírky online: denní obnova cen ze Scryfallu, kurz ČNB pro koruny, historie
/// hodnoty sbírky (graf, změna za týden) a upozornění, když karta ze seznamu Chci spadne
/// na cílovou cenu. Ceny se ptají nejvýš jednou denně (Scryfall je mění jednou denně).
/// Kurz a historie jsou jen na zařízení (`PriceStore`), do účtu se nesynchronizují.
@MainActor @Observable
final class PriceTracker {
    /// Síť a upozornění zvenku, ať jdou testy a náhledy bez internetu.
    struct Dependencies: Sendable {
        var fetchRates: @Sendable () async throws -> ExchangeRates
        var fetchCards: @Sendable ([String]) async throws -> [CardPrinting]
        var fetchShopPrices: @Sendable (String) async throws -> ShopPrices
        var notify: @Sendable ([PriceAlert], ExchangeRates?) async -> Void
    }

    private(set) var rates: ExchangeRates?
    private(set) var history = PriceHistory()
    private(set) var isRefreshing = false
    /// Poslední chyba obnovy cen česky (offline…), `nil` když vše prošlo.
    private(set) var problem: String?

    @ObservationIgnored private let store: PriceStore
    @ObservationIgnored private let dependencies: Dependencies
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var ratesCheckedAt: Date?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var shopCache: [String: (prices: ShopPrices, at: Date)] = [:]

    init(store: PriceStore, dependencies: Dependencies, clock: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.dependencies = dependencies
        self.clock = clock
    }

    var today: String { pragueDay(clock()) }

    /// Kurz pro výpočty: poslední známý, jinak přibližný (aplikace nikdy neukazuje prázdno).
    var effectiveRates: ExchangeRates { rates ?? .fallback }

    func load() async {
        guard !loaded else { return }
        let saved = await store.load()
        rates = saved.rates
        history = saved.history
        ratesCheckedAt = saved.ratesCheckedAt
        loaded = true
    }

    /// Obnoví kurz (jednou za 6 hodin) a ceny (když jsou starší než 20 hodin, nebo `force`),
    /// zapíše dnešní hodnotu sbírky a dá vědět o kartách, které nově spadly na cílovou cenu.
    func refresh(_ model: AppModel, force: Bool = false) async {
        await load()
        await model.load()
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        problem = nil

        if force || ratesCheckedAt.map({ clock().timeIntervalSince($0) > 6 * 3600 }) ?? true {
            if let fresh = try? await dependencies.fetchRates() {
                rates = fresh
                ratesCheckedAt = clock()
            }
        }

        if force || pricesAreStale(model.library, now: model.now) {
            let ids = libraryCardIds(model.library)
            if !ids.isEmpty {
                do {
                    let cards = try await dependencies.fetchCards(ids)
                    let before = model.library.wishlist
                    model.applyFreshCards(cards)
                    let alerts = newPriceAlerts(before: before, after: model.library.wishlist)
                    if !alerts.isEmpty { await dependencies.notify(alerts, rates) }
                } catch {
                    problem = String(localized: "Ceny se nepodařilo obnovit. Zkusím to znovu, až bude internet.")
                }
            }
        }

        history = recordSnapshot(history, model.library.collection, wishlist: model.library.wishlist, day: today)
        await save()
    }

    /// Po změně sbírky nebo Chci (přidání, smazání) přepíše dnešní bod grafu, ať hodnota sedí.
    func libraryChanged(_ library: Library) {
        guard loaded, !history.snapshots.isEmpty else { return }
        history = recordSnapshot(history, library.collection, wishlist: library.wishlist, day: today)
        Task { await save() }
    }

    private func save() async {
        try? await store.save(StoredPrices(rates: rates, ratesCheckedAt: ratesCheckedAt, history: history))
    }

    // MARK: - Pro obrazovky

    func weeklyChange(_ collection: [CardEntry], currency: PriceCurrency = .eur) -> ValueChange? {
        valueChange(history, collection, today: today, currency: currency)
    }

    /// Cena karty z Chci (EUR) za posledních 30 dní.
    func wishPoints(_ key: String) -> [ValuePoint] {
        wishPriceHistory(history, key: key, today: today)
    }

    func points(days: Int, currency: PriceCurrency = .eur) -> [ValuePoint] {
        valuePoints(history, today: today, days: days, currency: currency)
    }

    /// Ceny z českých e-shopů pro kartu (podle anglického jména). Drží se 6 hodin v paměti,
    /// server (functions/api/shop-prices) má vlastní cache.
    func shopPrices(for name: String) async throws -> ShopPrices {
        if let cached = cachedShopPrices(for: name) { return cached }
        let prices = try await dependencies.fetchShopPrices(name)
        shopCache[name] = (prices, clock())
        return prices
    }

    /// Ceny z obchodů, když je máme v paměti (ať se sekce při znovuotevření nenačítá).
    func cachedShopPrices(for name: String) -> ShopPrices? {
        guard let cached = shopCache[name], clock().timeIntervalSince(cached.at) < 6 * 3600 else { return nil }
        return cached.prices
    }
}

extension AppModel {
    /// Čerstvá data karet ze Scryfallu (ceny, legalita…) do celé knihovny.
    func applyFreshCards(_ cards: [CardPrinting]) {
        let now = now
        change { $0 = refreshCards($0, cards, now: now) }
    }
}

// MARK: - Ukládání

struct StoredPrices: Codable, Sendable {
    var rates: ExchangeRates?
    var ratesCheckedAt: Date?
    var history: PriceHistory

    static let empty = StoredPrices(rates: nil, ratesCheckedAt: nil, history: PriceHistory())
}

protocol PriceStore: Sendable {
    func load() async -> StoredPrices
    func save(_ prices: StoredPrices) async throws
}

/// `Application Support/karticky-prices-v1.json`; poškozený nebo chybějící soubor = prázdná historie.
actor FilePriceStore: PriceStore {
    nonisolated let url: URL

    init(directory: URL? = nil) {
        let support = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appending(path: "karticky-prices-v1.json")
    }

    func load() -> StoredPrices {
        guard let data = try? Data(contentsOf: url), let prices = try? JSONDecoder().decode(StoredPrices.self, from: data)
        else { return .empty }
        return prices
    }

    func save(_ prices: StoredPrices) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(prices).write(to: url, options: [.atomic])
    }
}

actor MemoryPriceStore: PriceStore {
    private(set) var prices: StoredPrices

    init(_ prices: StoredPrices = .empty) {
        self.prices = prices
    }

    func load() -> StoredPrices { prices }
    func save(_ prices: StoredPrices) { self.prices = prices }
}

// MARK: - Síť

enum PriceNetwork {
    /// Denní kurz ČNB (text, aktualizuje se ve všední dny po 14:30).
    static let cnbURL = URL(
        string: "https://www.cnb.cz/cs/financni-trhy/devizovy-trh/kurzy-devizoveho-trhu/kurzy-devizoveho-trhu/denni_kurz.txt"
    ) ?? URL(fileURLWithPath: "/")
    static let shopPricesURL = URL(string: "https://karticky-9w4.pages.dev/api/shop-prices") ?? URL(fileURLWithPath: "/")

    enum Failure: Error {
        case badResponse
    }

    static func fetchRates() async throws -> ExchangeRates {
        let (data, response) = try await URLSession.shared.data(from: cnbURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(bytes: data, encoding: .utf8),
              let rates = parseCnbRates(text)
        else { throw Failure.badResponse }
        return rates
    }

    static func fetchShopPrices(_ name: String) async throws -> ShopPrices {
        let url = shopPricesURL.appending(queryItems: [URLQueryItem(name: "name", value: name)])
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.badResponse }
        return try JSONDecoder().decode(ShopPrices.self, from: data)
    }

    static func fetchCards(_ ids: [String]) async throws -> [CardPrinting] {
        try await ScryfallClient.shared.collection(ids.map(CardIdentifier.id)).found
    }
}

extension PriceTracker {
    static func live() -> PriceTracker {
        PriceTracker(
            store: FilePriceStore(),
            dependencies: Dependencies(
                fetchRates: PriceNetwork.fetchRates,
                fetchCards: PriceNetwork.fetchCards,
                fetchShopPrices: PriceNetwork.fetchShopPrices,
                notify: { alerts, rates in await PriceNotifications.post(alerts, rates: rates) }
            )
        )
    }

    #if DEBUG
    /// Tracker bez sítě s týdnem historie pro náhledy a snapshoty.
    static func preview(_ library: Library = .sample) -> PriceTracker {
        let rates = ExchangeRates(date: "2026-12-09", eur: 24.305, usd: 20.876)
        var history = PriceHistory()
        let days = (0..<30).map { pragueDay(Date(timeIntervalSince1970: 1_794_916_800 - Double(29 - $0) * 86_400)) }
        for (index, day) in days.enumerated() {
            // Mírný růst se zakolísáním: starší ceny o pár procent nižší.
            let factor = 0.9 + 0.1 * Double(index) / 29 + (index % 4 == 0 ? -0.015 : 0)
            func scaled(_ entries: [CardEntry], _ factor: Double) -> [CardEntry] {
                entries.map { entry in
                    var changed = entry
                    var prices = entry.card.json["prices"]?.objectValue ?? [:]
                    for (key, value) in prices { prices[key] = value.numberValue.map { .number(roundTo2($0 * factor)) } ?? value }
                    changed.card.json["prices"] = .object(prices)
                    return changed
                }
            }
            // Karty z Chci postupně zlevňují (o 15 % za měsíc), ať je vidět křivka v hlídání ceny.
            let wishFactor = 1.15 - 0.15 * Double(index) / 29
            history = recordSnapshot(
                history, scaled(library.collection, factor), wishlist: scaled(library.wishlist, wishFactor), day: day
            )
        }
        history = recordSnapshot(history, library.collection, wishlist: library.wishlist, day: days.last ?? "")
        return PriceTracker(
            store: MemoryPriceStore(StoredPrices(rates: rates, ratesCheckedAt: nil, history: history)),
            dependencies: Dependencies(
                fetchRates: { rates }, fetchCards: { _ in [] },
                fetchShopPrices: { name in .sample(name) }, notify: { _, _ in }
            ),
            clock: { Date(timeIntervalSince1970: 1_794_916_800) }
        )
    }
    #endif
}

private func roundTo2(_ value: Double) -> Double { (value * 100).rounded() / 100 }

#if DEBUG
extension ShopPrices {
    /// Jako functions/api/shop-prices od 9. 12. 2026: jen odkazy na hledání v obchodech.
    static func sample(_ name: String) -> ShopPrices {
        let query = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        return ShopPrices(name: name, shops: [
            ShopResult(
                id: "cernyrytir", name: "Černý rytíř", searchUrl: URL(string: "https://cernyrytir.cz/search?q=\(query)"),
                status: .link, offers: []
            ),
            ShopResult(
                id: "najada", name: "Najada",
                searchUrl: URL(string: "https://www.najada.games/kusove-karty/magic-the-gathering/prodej-kusovek/vyhledavani?q=\(query)"),
                status: .link, offers: []
            ),
            ShopResult(
                id: "blacklotus", name: "Blacklotus", searchUrl: URL(string: "https://www.blacklotus.cz/vyhledavani/?string=\(query)"),
                status: .link, offers: []
            )
        ])
    }
}
#endif
