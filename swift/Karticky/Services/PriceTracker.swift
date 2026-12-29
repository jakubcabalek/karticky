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
    @ObservationIgnored private let pendingSave = SaveDebouncer()
    @ObservationIgnored private let retry = LoadRetry()
    /// Historie má ceny všech karet za desítky dní (megabajty), po každém ťuknutí se proto nezapisuje.
    @ObservationIgnored var saveDelay: Duration = .seconds(2)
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
        let saved: StoredPrices
        do {
            saved = try await store.load()
        } catch {
            retry.start { [weak self] in await self?.load() }
            return
        }
        retry.stop()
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
        // Bez historie by se uložená přepsala prázdnou, bez knihovny by se do grafu zapsala nula.
        guard loaded, model.isLoaded, !isRefreshing else { return }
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
                    let fetched = try await dependencies.fetchCards(ids)
                    let cards = await Task.detached { sharingRepeatedData(fetched) }.value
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
        await write()
    }

    /// Po změně sbírky nebo Chci (přidání, smazání) přepíše dnešní bod grafu, ať hodnota sedí.
    func libraryChanged(_ library: Library) {
        guard loaded, !history.snapshots.isEmpty else { return }
        history = recordSnapshot(history, library.collection, wishlist: library.wishlist, day: today)
        pendingSave.schedule(after: saveDelay) { [weak self] in await self?.write() }
    }

    /// Zapíše hned, co ještě čeká na zápis (aplikace jde do pozadí).
    func saveNow() async {
        guard pendingSave.isPending else { return }
        await write()
    }

    private func write() async {
        pendingSave.cancel()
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
    /// Chyba = ceny na disku jsou, ale teď nejdou přečíst (`FileUnreadable`).
    func load() async throws -> StoredPrices
    func save(_ prices: StoredPrices) async throws
}

/// `Application Support/karticky-prices-v1.json`; poškozený nebo chybějící soubor = prázdná historie.
actor FilePriceStore: PriceStore {
    static let fileName = "karticky-prices-v1.json"
    private nonisolated let file: JSONFileStore<StoredPrices>
    nonisolated var url: URL { file.url }

    init(directory: URL? = nil) {
        // Bez řazení klíčů, jak se ceny zapisovaly vždycky.
        file = JSONFileStore(fileName: Self.fileName, directory: directory, sortedKeys: false)
    }

    func load() throws -> StoredPrices { try file.load() ?? .empty }
    func save(_ prices: StoredPrices) throws { try file.write(prices) }
}

actor MemoryPriceStore: PriceStore {
    private(set) var prices: StoredPrices
    private(set) var saves = 0

    /// Test: kolikrát ještě má načtení selhat.
    private var failingLoads: Int

    init(_ prices: StoredPrices = .empty, failingLoads: Int = 0) {
        self.prices = prices
        self.failingLoads = failingLoads
    }

    func load() throws -> StoredPrices {
        if failingLoads > 0 {
            failingLoads -= 1
            throw FileUnreadable(underlying: CocoaError(.fileReadNoPermission))
        }
        return prices
    }

    func save(_ prices: StoredPrices) {
        self.prices = prices
        saves += 1
    }
}
