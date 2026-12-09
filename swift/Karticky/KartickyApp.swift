import KartickyCore
import SwiftUI

@main
struct KartickyApp: App {
    @State private var model = AppModel.live()
    @State private var prices = PriceTracker.live()
    @State private var game = GameModel.live()
    @State private var stats = StatsModel.live()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(PriceSettings.currencyKey) private var priceCurrency = PriceCurrency.eur
    @AppStorage(PriceSettings.inCzkKey) private var pricesInCzk = false

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(prices)
                .environment(game)
                .environment(stats)
                .environment(
                    \.priceDisplay,
                    PriceSettings.display(currency: priceCurrency, inCzk: pricesInCzk, rates: prices.effectiveRates)
                )
                .task { await model.load() }
                .task { await game.load() }
                .task { await stats.load() }
                .onChange(of: model.library) { _, library in prices.libraryChanged(library) }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            // Při každém návratu do aplikace: ceny jsou nejvýš den staré (víckrát denně se nic nestahuje).
            case .active: Task { await prices.refresh(model) }
            // Odcházející aplikace uloží hned, ne až po zpoždění.
            default:
                Task { await model.saveNow() }
                Task { await game.saveNow() }
                Task { await stats.saveNow() }
                PriceBackgroundRefresh.schedule()
            }
        }
        .backgroundTask(.appRefresh(PriceBackgroundRefresh.identifier)) { [model, prices] in
            PriceBackgroundRefresh.schedule()
            await prices.refresh(model)
            await model.saveNow()
        }
    }
}

extension AppModel {
    static func live() -> AppModel {
        #if DEBUG
        // Ladicí spuštění s ukázkovou knihovnou (screenshoty): -KartickySampleLibrary
        if ProcessInfo.processInfo.arguments.contains("-KartickySampleLibrary") {
            return AppModel(store: MemoryLibraryStore(.sample), library: .sample)
        }
        #endif
        return AppModel(store: FileLibraryStore())
    }
}
