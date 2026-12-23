import Foundation
import KartickyCore
import KartickyUI
import Testing
@testable import Karticky

/// Sběr alertů z obnovy cen (volá se mimo hlavní vlákno).
private actor AlertLog {
    private(set) var keys: [String] = []
    func add(_ alerts: [PriceAlert]) { keys += alerts.map(\.entry.key) }
}

@MainActor
struct PriceTrackerTests {
    private func card(_ eur: Double) -> CardPrinting {
        CardPrinting(json: ["id": .string("bolt"), "name": .string("Lightning Bolt"), "prices": .object(["eur": .number(eur)])])
    }

    @Test func dailyRefreshUpdatesPricesRecordsValueAndAlerts() async throws {
        let now = Date(timeIntervalSince1970: 1_796_810_400) // 9. 12. 2026 11:00 v Praze
        let model = AppModel(store: MemoryLibraryStore(), library: Library(), clock: { now })
        model.add(card(2), to: .collection, quantity: 2)
        model.add(card(2), to: .wishlist)
        model.setTargetPrice("bolt:nonfoil", to: 1.5)

        let log = AlertLog()
        let store = MemoryPriceStore()
        let cheaper = card(1.2)
        let tracker = PriceTracker(
            store: store,
            dependencies: .init(
                fetchRates: { ExchangeRates(date: "2026-12-09", eur: 25, usd: 21) },
                fetchCards: { ids in ids == ["bolt"] ? [cheaper] : [] },
                fetchShopPrices: { ShopPrices(name: $0, shops: []) },
                notify: { alerts, _ in await log.add(alerts) }
            ),
            clock: { now }
        )

        await tracker.refresh(model)
        #expect(tracker.rates?.eur == 25)
        #expect(model.library.collection[0].card.prices.eur == 1.2)
        #expect(model.library.pricesUpdatedAt != nil)
        #expect(await log.keys == ["bolt:nonfoil"])
        #expect(tracker.history.snapshots.map(\.day) == ["2026-12-09"])
        #expect(tracker.history.snapshots[0].total == 2.4)
        #expect(await store.prices.history == tracker.history)

        // Druhá obnova týž den nic nestahuje ani znovu neupozorňuje.
        await tracker.refresh(model)
        #expect(await log.keys == ["bolt:nonfoil"])
    }

    @Test func offlineRefreshKeepsDataAndSaysWhy() async {
        let model = AppModel(store: MemoryLibraryStore(), library: Library())
        model.add(card(2), to: .collection)
        let tracker = PriceTracker(
            store: MemoryPriceStore(),
            dependencies: .init(
                fetchRates: { throw URLError(.notConnectedToInternet) },
                fetchCards: { _ in throw URLError(.notConnectedToInternet) },
                fetchShopPrices: { _ in throw URLError(.notConnectedToInternet) },
                notify: { _, _ in }
            )
        )
        await tracker.refresh(model)
        #expect(tracker.rates == nil)
        #expect(tracker.effectiveRates == .fallback)
        #expect(tracker.problem != nil)
        #expect(model.library.collection[0].card.prices.eur == 2)
        #expect(tracker.history.snapshots.count == 1)
    }

    @Test func libraryChangesAreWrittenOnceAndAtLatestInBackground() async {
        let model = AppModel(store: MemoryLibraryStore(), library: Library())
        model.add(card(2), to: .collection)
        let store = MemoryPriceStore()
        let tracker = PriceTracker(
            store: store,
            dependencies: .init(
                fetchRates: { ExchangeRates(date: "2026-12-09", eur: 25, usd: 21) }, fetchCards: { _ in [] },
                fetchShopPrices: { ShopPrices(name: $0, shops: []) }, notify: { _, _ in }
            )
        )
        tracker.saveDelay = .seconds(60)
        await tracker.refresh(model)
        let saved = await store.saves
        for quantity in 2...5 {
            model.setQuantity("bolt:nonfoil", in: .collection, to: quantity)
            tracker.libraryChanged(model.library)
        }
        // Graf je aktuální hned, soubor čeká na odklad.
        #expect(tracker.history.snapshots.last?.cards == 5)
        #expect(await store.saves == saved)
        await tracker.saveNow()
        #expect(await store.saves == saved + 1)
        #expect(await store.prices.history == tracker.history)
        await tracker.saveNow()
        #expect(await store.saves == saved + 1)
    }

    @Test func priceDisplayKeepsSourceCurrencyUnlessCrownsAreOn() {
        let rates = ExchangeRates(date: "2026-12-09", eur: 25, usd: 20)
        let euro = PriceDisplay()
        #expect(euro.format(12.5) == formatPrice(12.5, .eur))
        #expect(euro.formatChange(-1.2) == "\u{2212}" + formatPrice(1.2, .eur))
        #expect(euro.source == "Cardmarket")
        let dollar = PriceDisplay(currency: .usd)
        #expect(dollar.format(3) == formatPrice(3, .usd))
        #expect(dollar.source == "TCGplayer")
        let crowns = PriceDisplay(currency: .usd, czkRates: rates)
        #expect(crowns.format(3) == formatCzk(60))
        #expect(crowns.formatChange(1) == "+" + formatCzk(20))
        #expect(crowns.amount(2) == 40)
        #expect(PriceSettings.display(currency: .eur, inCzk: false, rates: rates).czkRates == nil)
        #expect(PriceSettings.display(currency: .eur, inCzk: true, rates: rates).czkRates == rates)
    }
}
