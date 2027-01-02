import KartickyCore
import KartickyUI
import SnapshotTesting
import SwiftUI
import XCTest
@testable import Karticky

/// Hlavní obrazovky na iPadu na výšku a na šířku (tmavý režim, běžné písmo). Telefonní varianty
/// a velké písmo hlídá `ScreenSnapshots`.
@MainActor
final class PadSnapshots: XCTestCase {
    func testCollection() async {
        let tracker = PriceTracker.preview()
        await tracker.load()
        verify(tracker: tracker) { tabbed(.collection) { CollectionScreen() } }
    }
    func testCard() throws {
        let key = try XCTUnwrap(Library.sample.collection.first { $0.card.id == "counterspell" }).key
        verify { tabbed(.collection) { NavigationStack { CollectionCardScreen(key: key) } } }
    }
    func testWishlist() { verify { tabbed(.collection) { CollectionScreen(path: [.wishlist]) } } }
    func testDecks() { verify { tabbed(.decks) { DecksScreen() } } }
    func testDeckDetail() { verify { tabbed(.decks) { NavigationStack { DeckDetailScreen(deckId: "atraxa") } } } }
    func testDeckAnalysis() { verify { tabbed(.decks) { NavigationStack { DeckDetailScreen(deckId: "atraxa", tab: .analysis) } } } }
    func testGameHub() { verify { tabbed(.game) { GameHubScreen().environment(GameModel.preview()) } } }
    func testSearchResults() { verify { tabbed(.search) { SearchScreen(query: "a") } } }
    func testGame() { verify { LifeScreen().environment(GameModel.preview()) } }
    func testGameSixPlayers() { verify { LifeScreen().environment(GameModel.preview(players: 6)) } }
    func testScan() { verify { ScanScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: .sample())) } }

    override func setUp() async throws { UserDefaults.standard.removeObject(forKey: TableSeatings.storageKey) }

    /// Obrazovka s postranní lištou jako v `RootView` (samotný `TabView` se vyfotí prázdný).
    private func tabbed<Screen: View>(_ tab: AppTab, @ViewBuilder screen: () -> Screen) -> some View {
        HStack(spacing: 0) {
            AppSideRail(selection: .constant(tab)) {}
            screen()
        }
    }

    private func verify<Content: View>(
        tracker: PriceTracker? = nil, file: StaticString = #filePath, testName: String = #function, line: UInt = #line,
        @ViewBuilder content: () -> Content
    ) {
        let screen = content().environment(AppModel.preview()).environment(StatsModel.preview()).environment(tracker)
        for device in [SnapshotDevice.padPortrait, .padLandscape] {
            let traits = SnapshotVariant.darkStandard.traits(scale: device.scale, isPad: true)
            let config = ViewImageConfig(safeArea: device.safeArea, size: device.size, traits: traits)
            assertSnapshot(
                of: styled(screen, .darkStandard),
                as: .image(
                    drawHierarchyInKeyWindow: true, precision: 0.998, perceptualPrecision: 0.93,
                    layout: .device(config: config), traits: traits
                ),
                named: device.name, record: snapshotRecord, file: file, testName: testName, line: line
            )
        }
    }
}
