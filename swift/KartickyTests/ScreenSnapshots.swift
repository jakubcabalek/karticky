import KartickyCore
import KartickyUI
import SnapshotTesting
import SwiftUI
import XCTest
@testable import Karticky

/// Obrazovky s mock daty (bez sítě): každá záložka, seznam Chci a skenování.
@MainActor
final class ScreenSnapshots: XCTestCase {
    func testCollection() { verify { tabbed(.collection) { CollectionScreen() } } }
    func testNotice() {
        verify {
            VStack(spacing: 12) {
                NoticeBar(notice: AppNotice("12 karet uloženo do Sbírky", action: .open {})) {}
                NoticeBar(notice: AppNotice("Smazáno ze Sbírky: Counterspell", systemImage: "trash", action: .undo {})) {}
            }
            .frame(maxHeight: .infinity)
            .kartickyScreenBackground()
        }
    }
    func testCollectionFiltered() {
        let filters = CollectionFilters(types: [.creature, .artifact], finish: .nonfoil, maxPrice: 20)
        verify { tabbed(.collection) { CollectionScreen(filters: filters) } }
    }
    func testCollectionFiltersSheet() {
        let filters = CollectionFilters(types: [.creature, .instant], colors: [.blue], minPrice: 1, maxPrice: 5)
        verify { CollectionFiltersSheet(filters: .constant(filters), collection: Library.sample.collection, priceUnit: "€") }
    }
    func testCollectionCard() throws {
        let key = try XCTUnwrap(Library.sample.collection.first { $0.card.id == "counterspell" }).key
        verify { tabbed(.collection) { NavigationStack { CollectionCardScreen(key: key) } } }
    }
    func testCollectionEmpty() { verify(model: .preview(Library())) { tabbed(.collection) { CollectionScreen() } } }
    func testDecks() { verify { tabbed(.decks) { DecksScreen() } } }
    func testDecksEmpty() { verify(model: .preview(Library())) { tabbed(.decks) { DecksScreen() } } }
    func testDeckDetail() { verify { tabbed(.decks) { DecksScreen(path: ["atraxa"]) } } }
    func testDeckDetailAnalysis() {
        verify { tabbed(.decks) { NavigationStack { DeckDetailScreen(deckId: "atraxa", tab: .analysis) } } }
    }
    /// Zobrazení karet v balíčku: Ilustrace, Velké obrázky a Jen text (Seznam je v testDeckDetail).
    func testDeckCardArtRows() {
        verify { cardSample { entries in ForEach(entries) { DeckCardArtRow(entry: $0, owned: 0) } } }
    }
    func testDeckCardTiles() {
        verify {
            cardSample { entries in
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                    ForEach(entries) { DeckCardTile(entry: $0, owned: $0.quantity) }
                }
            }
        }
    }
    func testDeckCardTextRows() {
        verify { cardSample { entries in ForEach(entries) { DeckCardTextRow(entry: $0, owned: 1) } } }
    }
    func testPrintingPickerGrid() {
        UserDefaults.standard.removeObject(forKey: "printingPickerLayout")
        let cards = Library.sample.collection.map(\.card)
        verify {
            NavigationStack {
                PrintingPickerScreen(card: cards[0], current: Library.sample.collection[0], preloaded: Array(cards.prefix(6))) { _, _ in }
            }
        }
    }
    func testDeckDetailPlay() {
        verify { tabbed(.decks) { NavigationStack { DeckDetailScreen(deckId: "atraxa", tab: .play) } } }
    }
    func testGoldfish() { verify { NavigationStack { GoldfishScreen(game: .preview()) } } }
    func testCardDeckUsage() throws {
        let card = try XCTUnwrap(Library.sample.collection.first { $0.card.id == "counterspell" }).card
        verify { ScrollView { CardDeckUsageSection(card: card).padding(20) }.kartickyScreenBackground() }
    }
    func testShoppingList() { verify { tabbed(.decks) { NavigationStack { ShoppingListScreen() } } } }
    func testDeckConflicts() { verify { tabbed(.decks) { NavigationStack { DeckConflictsScreen() } } } }
    func testBuildFromCollection() { verify { tabbed(.decks) { NavigationStack { BuildFromCollectionScreen(build: .sample(.sample)) } } } }
    func testEdhrec() { verify { EdhrecSheet(deckId: "atraxa", preloaded: .sample) } }
    func testDeckBracket() {
        verify { ScrollView { DeckBracketPanel(deck: Library.sample.decks[0], precomputed: .preview).padding() } }
    }
    func testDeckTune() {
        verify { ScrollView { DeckTunePanel(deck: Library.sample.decks[0], precomputed: .preview).padding() } }
    }
    func testDeckDuel() {
        verify { ScrollView { DeckDuelPanel(deck: Library.sample.decks[0], precomputed: .preview).padding() } }
    }
    func testDeckHeadToHead() {
        verify { ScrollView { DeckHeadToHeadPanel(deck: Library.sample.decks[0], precomputed: .preview).padding() } }
    }
    func testSimulatedGames() { verify { SimulatedGamesSheet(entries: SimulatedGameEntry.samples) } }
    func testGameReplay() {
        verify { NavigationStack { GameReplayScreen(entry: SimulatedGameEntry.samples[0], preloaded: .preview) } }
    }
    func testDeckSuggestions() { verify { DeckSuggestionsSheet(deckId: "atraxa", suggestions: .sample) } }
    func testDeckShareCard() { verify { ScrollView { DeckShareCard(deck: Library.sample.decks[0], art: []) } } }
    func testWishlist() { verify { tabbed(.collection) { CollectionScreen(path: [.wishlist]) } } }
    func testWishlistEmpty() { verify(model: .preview(Library())) { tabbed(.collection) { CollectionScreen(path: [.wishlist]) } } }
    func testGameHub() { verify { tabbed(.game) { GameHubScreen().environment(GameModel.preview()) } } }
    func testGameHubFresh() { verify { tabbed(.game) { GameHubScreen().environment(GameModel.previewFresh()) } } }
    func testTableOdds() {
        verify { tabbed(.game) { NavigationStack { TableOddsScreen(odds: .preview()) {} }.environment(GameModel.previewFresh()) } }
    }
    func testGame() { verify { LifeScreen().environment(GameModel.preview()).environment(StatsModel.preview()) } }
    func testGameTwoPlayers() { verify { LifeScreen().environment(GameModel.preview(players: 2)).environment(StatsModel.preview()) } }
    func testGameSixPlayers() { verify { LifeScreen().environment(GameModel.preview(players: 6)).environment(StatsModel.preview()) } }
    /// Časovač na tah (zbývá 1:00, čas je i v ovládání) a sbalené ovládání s odpočtem celé hry.
    func testGameTurnTimer() {
        verify { LifeScreen().environment(GameModel.preview(timer: .turn)).environment(StatsModel.preview()) }
    }
    func testGameTotalTimer() {
        verify { LifeScreen().environment(GameModel.preview(players: 6, timer: .game)).environment(StatsModel.preview()) }
    }
    /// Zvolené rozložení: já v čele a ostatní po levé a pravé straně, a výběr rozložení.
    func testGameHeadOfTable() throws {
        try chooseLayout(players: 3, summary: "Já dole, vlevo 1, vpravo 1")
        verify { LifeScreen().environment(GameModel.preview(players: 3)).environment(StatsModel.preview()) }
    }
    func testGameHeadOfTableTotalTimer() throws {
        try chooseLayout(players: 3, summary: "Já dole, vlevo 1, vpravo 1")
        verify { LifeScreen().environment(GameModel.preview(players: 3, timer: .game)).environment(StatsModel.preview()) }
    }
    func testGameTwoPerSide() throws {
        try chooseLayout(players: 4, summary: "Já vlevo, vlevo 1, vpravo 2")
        verify { LifeScreen().environment(GameModel.preview()).environment(StatsModel.preview()) }
    }
    func testTableLayout() throws {
        try chooseLayout(players: 4, summary: "Já dole, vlevo 1, nahoře 1, vpravo 1")
        verify { NavigationStack { TableLayoutScreen() }.environment(GameModel.preview()).environment(StatsModel.preview()) }
    }
    private func chooseLayout(players: Int, summary: String) throws {
        var seatings = TableSeatings()
        let layout = try XCTUnwrap(TableLayout.options(players: players).first { $0.summary(mySeat: 0) == summary })
        seatings.choose(layout, mySeat: 0)
        UserDefaults.standard.set(seatings.rawValue, forKey: TableSeatings.storageKey)
    }
    /// Volba rozložení je v UserDefaults: žádný snímek nesmí ovlivnit ty ostatní.
    override func setUp() async throws { UserDefaults.standard.removeObject(forKey: TableSeatings.storageKey) }
    override func tearDown() async throws { UserDefaults.standard.removeObject(forKey: TableSeatings.storageKey) }
    func testDice() { verify { DiceSheet(random: { 0.42 }) } }
    /// Panel se životy a štítky od velitelů, stránka commander damage (Tomáš dostal 7 od Kuby) a stránka jedu (Eva 3).
    func testGameCommanderDamagePage() {
        let model = GameModel.preview()
        let players = model.game.players
        verify {
            VStack(spacing: 8) {
                panel(players[2], page: .life)
                panel(players[2], page: .commander(CommanderDamageSource(playerId: "p1")))
                panel(players[1], page: .counter(.poison))
            }
            .padding(8)
            .background(Color.black)
            .environment(model)
        }
    }
    /// Žetony v úzkém panelu čtyř hráčů a v širokém: popisek počítadla se nesmí zmáčknout do sloupce.
    func testGamePlayerTray() {
        let model = GameModel.preview()
        let player = model.game.players[2]
        verify {
            VStack(alignment: .leading, spacing: 8) {
                PlayerTray(player: player, showsTax: true) {}.frame(width: 190)
                PlayerTray(player: player, showsTax: true) {}
            }
            .padding(8)
            .background(Color.black)
            // Stejný strop velikosti písma jako LifeScreen.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .environment(model)
        }
    }
    private func panel(_ player: LifePlayer, page: PanelPage) -> PlayerPanel {
        PlayerPanel(player: player, status: PanelStatus(), trayOpen: false, changeLife: { _ in }, toggleTray: {}, page: page)
    }
    func testGameSetup() { verify { GameSetupSheet().environment(GameModel.preview()).environment(StatsModel.preview()) } }
    func testSearch() {
        // Poslední hledání zůstávají v simulátoru po ručním zkoušení aplikace.
        UserDefaults.standard.removeObject(forKey: "recentSearches")
        verify { tabbed(.search) { SearchScreen() } }
    }
    func testSearchResults() { verify { tabbed(.search) { SearchScreen(query: "a") } } }
    func testRules() { verify { NavigationStack { RulesScreen() } } }
    func testCardInteraction() {
        verify {
            NavigationStack {
                CardInteractionScreen(
                    mine: .interactionSample("Murder"), theirs: .interactionSample("Darksteel Colossus"), loadsRulings: false
                )
            }
        }
    }
    func testWinFinder() { verify { NavigationStack { WinFinderScreen(board: .sample) } } }
    func testWinPlan() throws {
        let plan = try winPlan(.sample)
        verify { NavigationStack { WinPlanScreen(plan: plan, board: .sample) } }
    }
    func testWinPlanDependingOnBlocks() throws {
        let plan = try winPlan(.sampleDependingOnBlocks)
        XCTAssertNil(plan.commonReply)
        verify { NavigationStack { WinPlanScreen(plan: plan, board: .sampleDependingOnBlocks) } }
    }
    func testWinWalkthrough() throws {
        let plan = try winPlan(.sampleDependingOnBlocks)
        verify { WinWalkthrough(plan: plan, index: plan.steps.count) }
    }
    private func winPlan(_ board: WinBoard) throws -> WinPlan {
        guard case .found(let plan) = WinFinder(board: board).search() else {
            XCTFail("Ukázka nemá výhru")
            throw CancellationError()
        }
        return plan
    }
    func testScan() { verify { ScanScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: .sample())) } }
    func testScanConfirmation() {
        let item = ScanBatch.sample(target: .quick(.collection)).items[0]
        verify {
            ScanConfirmation(item: item, destination: "Sbírka")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x1A1712))
        }
    }
    func testScanEmpty() {
        let batch = ScanBatch(target: .quick(.collection), startedAt: "t")
        verify { ScanScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: batch)) }
    }
    func testScanList() {
        verify { ScanListScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: .sample()), purpose: .all) {} }
    }
    func testBoosterEmpty() { verify { BoosterOpeningScreen(booster: .preview(cards: 0), usesCamera: false) } }
    func testBoosterScanning() { verify { BoosterOpeningScreen(booster: .preview(cards: 3), usesCamera: false) } }
    func testBoosterHit() {
        let booster = BoosterOpeningModel.preview(cards: 4)
        let item = booster.scan.batch.items[3]
        verify { BoosterHitReveal(item: item, booster: booster, wanted: true, animated: false) {} }
    }
    func testBoosterSummary() { verify { BoosterOpeningScreen(booster: .preview(cards: 4), showsSummary: true) } }
    func testBoosterSummaryWithoutComparison() {
        verify { BoosterOpeningScreen(booster: .preview(cards: 2, compared: false), showsSummary: true) }
    }
    func testDraftSets() { verify { DraftScreen(model: DraftModel(source: .preview, sets: DraftModel.previewSets)) } }
    func testDraftPick() { verify { DraftScreen(model: .preview()) } }
    func testDraftBuild() { verify { DraftScreen(model: .preview(finished: true)) } }
    func testDraftResume() throws {
        let store = JSONFileStore<DraftModel.Saved>(fileName: "draft-snapshot.json", directory: FileManager.default.temporaryDirectory)
        let draft = try XCTUnwrap(DraftModel.preview().draft)
        try store.write(DraftModel.Saved(draft: draft, deck: DraftDeck(), rivals: []))
        verify { DraftScreen(model: DraftModel(source: .preview, sets: DraftModel.previewSets, store: store)) }
    }
    func testStats() { verify { NavigationStack { StatsScreen() } } }
    func testStatsBreakdowns() {
        verify { ScrollView { StatsBreakdowns(playerKey: "id:kuba", matches: StatsModel.preview().data.matches).padding(20) } }
    }
    func testRecordMatch() { verify { RecordMatchSheet(date: Date(timeIntervalSince1970: 1_796_800_000)) } }
}

// Druhá půlka snímků je v rozšíření ve stejném souboru: SwiftLint hlídá délku těla typu (250 řádků)
// a složka referenčních snímků se jmenuje podle souboru, takže testy nejdou přesunout jinam.
extension ScreenSnapshots {
    func testPlayerSetup() {
        let model = GameModel.preview()
        model.change { $0.assign("p1", profileId: "kuba", deck: nil) }
        verify { NavigationStack { PlayerSetupScreen(playerId: "p1") }.environment(model) }
    }

    // MARK: - Ceny

    func testCollectionWithValue() async {
        let tracker = await loadedTracker()
        verify(tracker: tracker) { tabbed(.collection) { CollectionScreen() } }
    }

    func testCollectionValue() async {
        let tracker = await loadedTracker()
        verify(tracker: tracker) { NavigationStack { CollectionValueScreen() } }
    }

    func testCollectionValueCzk() async {
        let tracker = await loadedTracker()
        verify(tracker: tracker, display: PriceDisplay(czkRates: tracker.effectiveRates)) {
            NavigationStack { CollectionValueScreen() }
        }
    }

    func testPriceWatchCzk() async throws {
        let tracker = await loadedTracker()
        let entry = try XCTUnwrap(Library.sample.wishlist.first { $0.targetPrice != nil })
        _ = try await tracker.shopPrices(for: entry.card.name)
        verify(tracker: tracker, display: PriceDisplay(czkRates: tracker.effectiveRates)) {
            PriceWatchSheet(entry: entry)
        }
    }

    /// Film hry: úvod, křivky u zlomu hry a závěr.
    func testGameFilm() throws {
        let film = try XCTUnwrap(GameFilm(.preview))
        let script = FilmScript(film)
        for (name, seconds) in [("uvod", 2.4), ("zlom", try stop(script, at: .low, in: film)), ("zaver", script.duration)] {
            assertSnapshot(
                of: GameFilmFrame(film: film, script: script, seconds: seconds),
                as: .image(
                    precision: 0.998, perceptualPrecision: 0.93, layout: .fixed(width: 360, height: 640),
                    traits: SnapshotVariant.darkStandard.traits(scale: 3)
                ),
                named: name, record: snapshotRecord
            )
        }
    }

    /// Čas filmu, kdy zrovna stojí u momentu daného druhu.
    private func stop(_ script: FilmScript, at kind: FilmMoment.Kind, in film: GameFilm) throws -> Double {
        let index = try XCTUnwrap(film.moments.firstIndex { $0.kind == kind })
        return try XCTUnwrap(stride(from: 0, to: script.duration, by: 0.05).first { seconds in
            if case let .race(_, moment, progress) = script.scene(at: seconds) { return moment == index && progress > 0.5 }
            return false
        })
    }

    func testSettings() async {
        let tracker = await loadedTracker()
        verify(tracker: tracker) { SettingsScreen() }
    }

    func testAbout() { verify { NavigationStack { AboutScreen(version: "1.0.0 (1)") } } }

    /// Nastavení se zapnutými účty: přihlášení přes Apple a odkazem z e-mailu.
    func testSettingsAccount() async {
        let tracker = await loadedTracker()
        verify(tracker: tracker) { SettingsScreen().environment(AccountModel.preview()) }
    }

    /// Karty prvního ukázkového balíčku pod sebou na pozadí aplikace.
    private func cardSample<Content: View>(@ViewBuilder _ content: @escaping ([CardEntry]) -> Content) -> some View {
        let deck = Library.sample.decks[0]
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) { content(Array((deck.commander + deck.main).prefix(8))) }
                .padding(20)
        }
        .kartickyScreenBackground()
    }

    /// Tracker bez sítě s pevnými hodinami a měsícem historie.
    private func loadedTracker() async -> PriceTracker {
        let tracker = PriceTracker.preview()
        await tracker.load()
        return tracker
    }

    /// Obrazovka s naší lištou jako v `RootView`. Samotný `TabView` se bez okna vyfotí prázdný.
    private func tabbed<Screen: View>(_ tab: AppTab, @ViewBuilder screen: () -> Screen) -> some View {
        screen().safeAreaInset(edge: .bottom, spacing: 0) {
            AppTabBar(selection: .constant(tab)) {}
        }
    }

    /// První obrazovka vykreslená v okně má jinak složený navigační panel s hledáním;
    /// jedno vykreslení naprázdno před prvním snímkem to srovná.
    private static var warmedUp = false

    private func warmUp<Content: View>(_ content: Content) {
        guard !Self.warmedUp else { return }
        Self.warmedUp = true
        let window = UIWindow(frame: CGRect(origin: .zero, size: SnapshotDevice.pro.size))
        window.rootViewController = UIHostingController(rootView: content)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        window.isHidden = true
    }

    private func verify<Content: View>(
        model: AppModel = .preview(), tracker: PriceTracker? = nil, display: PriceDisplay? = nil,
        file: StaticString = #filePath, testName: String = #function, line: UInt = #line,
        @ViewBuilder content: () -> Content
    ) {
        let screen = content().environment(model).environment(StatsModel.preview()).environment(tracker)
            .environment(\.priceDisplay, display)
        warmUp(styled(screen, .lightStandard))
        for device in [SnapshotDevice.pro, SnapshotDevice.se] {
            for variant in SnapshotVariant.allCases {
                let traits = variant.traits(scale: device.scale)
                let config = ViewImageConfig(safeArea: device.safeArea, size: device.size, traits: traits)
                assertSnapshot(
                    of: styled(screen, variant),
                    // Bez vykreslení v okně je obrazovka na iOS 27 prázdná. Sklo a materiály se ale
                    // v okně skládají pokaždé trochu jinak (barva o pár %), proto tolerance barvy;
                    // podíl pixelů je přísný, takže změna textu nebo rozložení neprojde.
                    as: .image(
                        drawHierarchyInKeyWindow: true, precision: 0.998, perceptualPrecision: 0.93,
                        layout: .device(config: config), traits: traits
                    ),
                    named: "\(device.name)-\(variant.name)", record: snapshotRecord,
                    file: file, testName: testName, line: line
                )
            }
        }
    }
}
