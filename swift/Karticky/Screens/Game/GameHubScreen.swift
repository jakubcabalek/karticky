import KartickyCore
import KartickyUI
import SwiftUI

/// Záložka Hra: rozcestník všeho, co se děje u stolu. Nahoře počítadlo životů (pokračovat
/// v rozehrané hře, nebo začít novou), pod ním čtyři pomůcky u stolu (boj, výhra, kostky, pravidla)
/// a věci mimo hru (kurzy, statistiky her, booster, draft podle `ReleaseFeatures`). Počítadlo se otevře přes celou
/// obrazovku; dřív ho záložka ukazovala rovnou a Statistiky s Draftem byly schované za ikonami
/// v Balíčcích, Pravidla v Hledání.
struct GameHubScreen: View {
    @Environment(GameModel.self) private var model
    @Environment(StatsModel.self) private var stats
    @Environment(\.appLinks) private var links
    @Environment(\.tabReselected) private var tabReselected

    @State private var path: [Route] = []
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var counter: CounterStart?
    @State private var showsDice = false
    @State private var drafting = false
    @State private var openingBooster = false
    /// Kurzy stolu: drží se tady, ať je zavření obrazovky nezahodí.
    @State private var odds = TableOddsModel()
    /// Stůl zadaný ve výpočtu boje a v Najdi výhru, ze stejného důvodu.
    @State private var combatTable: CombatBoard?
    @State private var winTable: WinBoard?
    /// Rozdělaný draft a booster: řádek pak nabízí pokračování.
    @State private var draftWaits = false
    @State private var boosterCards = 0
    @State private var hasColumns = false

    private enum Route: Hashable {
        case odds, combat, win, rules, stats
    }

    /// Jak se počítadlo otevře: rovnou na panely, nebo s Nastavením hry (nová hra).
    enum CounterStart: String, Identifiable {
        case play, setup
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader("Hra") { ProfileButton() }
                    GameHubHero(game: model.game) { counter = $0 }
                    // Na iPadu vedle sebe, na telefonu pod sebou.
                    let layout = hasColumns
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                    layout {
                        VStack(alignment: .leading, spacing: 14) { atTheTable }
                        VStack(alignment: .leading, spacing: 14) { aroundTheGame }
                    }
                }
                .onGeometryChange(for: Bool.self) { $0.size.width >= 640 } action: { hasColumns = $0 }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollPosition($scroll)
            .kartickyScreenBackground(width: .medium)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .odds:
                    TableOddsScreen(odds: odds) {
                        path = []
                        counter = .play
                    }
                case .combat: CombatCalculatorScreen(saved: $combatTable, opensCamera: true)
                case .win: WinFinderScreen(saved: $winTable)
                case .rules: RulesScreen()
                case .stats: StatsScreen()
                }
            }
            .onChange(of: tabReselected) {
                if path.isEmpty { withAnimation { scroll.scrollTo(edge: .top) } }
                path = []
            }
        }
        .fullScreenCover(item: $counter) { start in
            LifeScreen(opensSetup: start == .setup) { counter = nil }
        }
        .fullScreenCover(isPresented: $drafting) {
            DraftScreen(onSaved: links.openDeck)
        }
        .fullScreenCover(isPresented: $openingBooster) { BoosterOpeningScreen() }
        .sheet(isPresented: $showsDice) { DiceSheet(random: model.random) }
        // Při otevření záložky a po každém zavření draftu nebo boosteru.
        .task(id: drafting || openingBooster) {
            guard !drafting, !openingBooster else { return }
            draftWaits = FileManager.default.fileExists(atPath: JSONFileStore<DraftModel.Saved>.draft.url.path)
            boosterCards = FileScanBatchStore(fileName: FileScanBatchStore.boosterFileName).load()?.cardCount ?? 0
        }
    }

    @ViewBuilder private var atTheTable: some View {
        Ornament("U stolu").padding(.top, 4)
        HubPanel {
            NavigationLink(value: Route.combat) {
                HubRowLabel(
                    "Vyfotit boj", detail: "Jak boj dopadne: vyfoť stůl, nebo ho zadej ručně",
                    systemImage: "camera.viewfinder", tint: .kartickyAccent
                )
            }
            NavigationLink(value: Route.win) {
                HubRowLabel(
                    "Najdi výhru", detail: "Ze stolu a z ruky, ještě v tomhle tahu", systemImage: "trophy",
                    tint: .kartickyWarning
                )
            }
            HubRow(
                "Kostky a mince", detail: "k4 až k100, mince a planární kostka", systemImage: "dice",
                tint: ManaColor.blue.color
            ) { showsDice = true }
            NavigationLink(value: Route.rules) {
                HubRowLabel(
                    "Pravidla", detail: "Pojmy česky a jak se potkají dvě karty", systemImage: "book.closed",
                    tint: ManaColor.black.color
                )
            }
        }
    }

    @ViewBuilder private var aroundTheGame: some View {
        Ornament("Před hrou a po hře").padding(.top, 4)
        HubPanel {
            NavigationLink(value: Route.odds) {
                HubRowLabel(
                    "Kdo dneska vyhraje?", detail: "Šance všech u stolu a tipy před hrou",
                    systemImage: "chart.line.uptrend.xyaxis", tint: .kartickyPositive
                )
            }
            NavigationLink(value: Route.stats) {
                HubRowLabel(
                    "Statistiky her", detail: Text(verbatim: statsDetail), systemImage: "chart.bar.fill",
                    tint: ManaColor.blue.color
                )
            }
            HubRow(
                boosterCards > 0 ? "Pokračovat v boosteru" : "Otevřít booster", detail: boosterDetail,
                systemImage: "sparkles", tint: .kartickyWarning
            ) { openingBooster = true }
            if ReleaseFeatures.draft {
                HubRow(
                    draftWaits ? "Pokračovat v draftu" : "Draft",
                    detail: draftWaits ? "Rozehraný draft čeká, kde jsi skončil" : "Ty a sedm botů, tři boostery",
                    systemImage: "square.stack.3d.up.fill", tint: ManaColor.green.color
                ) { drafting = true }
            }
        }
    }

    private var boosterDetail: LocalizedStringKey {
        guard boosterCards > 0 else { return "Ukazuj karty a uvidíš svoje štěstí" }
        return "Čeká na uložení do Sbírky: \(cardsWord(boosterCards))"
    }

    /// „9 her · 33 % výher“, bez her nápověda, odkud se berou.
    private var statsDetail: String {
        let overall = stats.myStats.overall
        guard overall.games > 0 else { return String(localized: "Výsledky se zapisují samy na konci hry") }
        let games = "\(overall.games) " + czechPlural(overall.games, "hra", "hry", "her")
        return games + " · \(Int((overall.winRate * 100).rounded())) % výher"
    }
}

// MARK: - Počítadlo

/// Panel počítadla životů: rozehraná hra se stavem hráčů a „Pokračovat“, jinak „Hrát“.
struct GameHubHero: View {
    let game: LifeGame
    let open: (GameHubScreen.CounterStart) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Rozehraná = někdo už měnil životy a ještě nikdo nevyhrál.
    private var inProgress: Bool { !game.history.isEmpty && game.winner == nil }

    var body: some View {
        GildedPanel(double: true, padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                Ornament(inProgress ? "Rozehraná hra" : "Počítadlo životů")
                if inProgress {
                    players
                } else {
                    Text(verbatim: summary)
                        .font(.cinzel(20, relativeTo: .title3))
                        .foregroundStyle(Color.kartickyHeading)
                    Text("Životy, jed, commander damage, žetony a tahy pro celý stůl.")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyLore)
                }
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    Button { open(.play) } label: {
                        Label(inProgress ? "Pokračovat" : "Hrát", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.gold)
                    Button { open(.setup) } label: {
                        Text(inProgress ? "Nová hra" : "Nastavit")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.kartickyHeading)
                            .padding(.horizontal, 16)
                            // Pod sebou (velké písmo) stejně široké jako Hrát/Pokračovat.
                            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 48)
                            .background(Capsule().fill(Color.kartickySurfaceRaised))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Otevře nastavení hry: formát, hráči a životy")
                }
            }
        }
    }

    /// „Commander · 4 hráči · 40 životů“
    private var summary: String {
        let count = game.players.count
        let format = game.format == .constructed ? nil : game.format?.label
        let players = "\(count) " + czechPlural(count, "hráč", "hráči", "hráčů")
        return ([format, players, "\(game.startingLife) životů"].compactMap { $0 }).joined(separator: " · ")
    }

    /// Hráči rozehrané hry: tečka v barvě panelu, jméno a životy; vyřazení zašedlí.
    private var players: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(game.players) { player in
                let out = game.defeat(player) != nil
                HStack(spacing: 8) {
                    Circle().fill(player.color.swatch).frame(width: 10, height: 10).accessibilityHidden(true)
                    Text(verbatim: player.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.kartickyHeading)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(verbatim: "\(player.life)")
                        .font(.cinzel(18, relativeTo: .title3))
                        .monospacedDigit()
                        .foregroundStyle(Color.kartickyPrice)
                }
                .opacity(out ? 0.45 : 1)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: "\(player.name): \(player.life)"))
            }
        }
    }
}

#if DEBUG
#Preview("Rozcestník") {
    GameHubScreen().environment(GameModel.preview()).environment(StatsModel.preview()).environment(AppModel.preview())
}
#endif
