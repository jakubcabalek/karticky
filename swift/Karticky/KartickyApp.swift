import KartickyCore
import KartickyUI
import SwiftUI

@main
struct KartickyApp: App {
    @State private var model = AppModel.live()
    @State private var prices = PriceTracker.live()
    @State private var game = GameModel.live()
    @State private var stats = StatsModel.live()
    @State private var account = AccountModel.live()
    @State private var sharedTable = SharedTable()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(PriceSettings.currencyKey) private var priceCurrency = PriceCurrency.eur
    @AppStorage(PriceSettings.inCzkKey) private var pricesInCzk = false

    private var display: PriceDisplay {
        PriceSettings.display(currency: priceCurrency, inCzk: pricesInCzk, rates: prices.effectiveRates)
    }

    private struct WidgetInput: Equatable {
        var collection: [CardEntry]
        var history: PriceHistory
        var display: PriceDisplay
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(prices)
                .environment(game)
                .environment(stats)
                .environment(account)
                .environment(sharedTable)
                .environment(\.priceDisplay, display)
                // Převzetí dat z Expo aplikace (jednou) proběhne před prvním načtením knihovny a hry.
                .task {
                    await ExpoTakeover.finished()
                    await model.load()
                    account.start(model)
                }
                .task {
                    await ExpoTakeover.finished()
                    await game.load()
                }
                .task { await stats.load() }
                .onChange(of: model.library) { _, library in
                    prices.libraryChanged(library)
                    account.libraryChanged()
                }
                // Odkaz pro přihlášení z e-mailu.
                .onOpenURL { url in Task { await account.handle(url) } }
                // Widget „Hodnota pokladu“: po změně sbírky, historie cen nebo volby měny.
                .task(id: WidgetInput(collection: model.library.collection, history: prices.history, display: display)) {
                    TreasureWidgetWriter.update(collection: model.library.collection, tracker: prices, display: display)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            // Při každém návratu do aplikace: ceny jsou nejvýš den staré (víckrát denně se nic nestahuje).
            case .active:
                Task { await prices.refresh(model) }
                // Změny z ostatních zařízení.
                Task { await account.pull() }
                // Sdílený stůl se po návratu znovu spojí.
                sharedTable.resume()
            // Odcházející aplikace uloží hned, ne až po zpoždění.
            default:
                Task { await model.saveNow() }
                Task { await game.saveNow() }
                if phase == .background { sharedTable.pause() }
                Task { await stats.saveNow() }
                Task { await prices.saveNow() }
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
