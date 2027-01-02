import KartickyCore
import KartickyUI
import SwiftUI

/// Detail balíčku (docs/redesign/Balicek.dc.html): hlavička v barvách velitele s jeho kartou,
/// dlaždice (počet karet, průměr many, co chybí a za kolik → do Chci) a pod nimi záložky:
/// Karty (karty po částech, návrhy), Rozbor (křivka many, legalita, typy, země a barvy)
/// a Hraní (odehrané hry, Bracket se simulací her, Tune). Karty se přidávají hledáním ve Scryfallu
/// nebo vložením seznamu.
struct DeckDetailScreen: View {
    let deckId: String
    /// Otevře jiný balíček v tomtéž zásobníku navigace (třeba právě udělanou kopii).
    var openDeck: (String) -> Void = { _ in }
    /// Záložka, která je vidět po otevření (náhledy a testy ukazují i ostatní).
    @State var tab: DeckDetailTab = .cards
    /// Záložky, které už byly vidět: zůstanou načtené (třeba spočítaná simulace), jen schované.
    @State private var visitedTabs: Set<DeckDetailTab> = []
    @AppStorage("deckCardsLayout") private var cardsLayout = DeckCardLayout.list
    @Environment(AppModel.self) private var model
    @Environment(StatsModel.self) private var matchStats
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: DeckSheet?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmingDelete = false
    @State private var copies = 0
    @State private var confirmingBuilt = false

    var body: some View {
        if let deck = model.deck(deckId) {
            content(deck)
        } else {
            ContentUnavailableView("Balíček už není", systemImage: "rectangle.stack.badge.minus")
                .kartickyScreenBackground()
        }
    }

    private func content(_ deck: Deck) -> some View {
        let stats = deckStats(deck)
        let missing = missingForDeck(deck, model.library.collection)
        return ScrollView {
            SidePaneLayout {
                DeckHeader(deck: deck)
                tiles(deck, stats: stats, missing: missing)
            } main: {
                tabPicker
                // Všechny záložky přes sebe; vidět je jen vybraná, ostatní mají nulovou výšku.
                // Navštívené zůstanou ve stromu, takže spočítaná simulace se přepnutím neztratí.
                ZStack(alignment: .top) {
                    tabPage(.cards) { cardsTab(deck, missing: missing) }
                    tabPage(.analysis) { analysisTab(deck, stats: stats) }
                    tabPage(.play) { playTab(deck) }
                }
                credit
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground(width: .wide)
        .kartickyNavigationTitle(verbatim: deck.name)
        .toolbar(.visible, for: .navigationBar)
        .toolbar { toolbar(deck) }
        .sheet(item: $sheet) { sheetView($0, deck: deck) }
        .alert("Přejmenovat balíček", isPresented: $renaming) {
            TextField("Název", text: $newName)
            Button("Uložit") { model.renameDeck(deckId, to: newName) }
            Button("Zrušit", role: .cancel) {}
        }
        .confirmationDialog(Text(verbatim: "Smazat „\(deck.name)“?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Smazat balíček", role: .destructive) {
                dismiss()
                model.deleteDeck(deckId)
            }
        } message: {
            Text("Karty ve sbírce zůstanou.")
        }
        .sensoryFeedback(.success, trigger: copies)
        .confirmationDialog("Balíček máš doma", isPresented: $confirmingBuilt, titleVisibility: .visible) {
            Button("Ano, chybějící karty dát do sbírky") { model.setDeckKind(deckId, to: .physical, addMissingToCollection: true) }
            Button("Jen označit") { model.setDeckKind(deckId, to: .physical) }
        } message: {
            Text("Přesune se mezi fyzické balíčky. Karty, které ve sbírce chyběly, si můžeš rovnou zapsat jako koupené.")
        }
    }

    @ViewBuilder
    private func sheetView(_ sheet: DeckSheet, deck: Deck) -> some View {
        switch sheet {
        case .search: DeckCardSearchSheet(deckId: deckId)
        case .missing: MissingCardsSheet(deckId: deckId)
        case .hand: SampleHandSheet(deck: deck)
        case .paste: DeckImportSheet(mode: .into(deckId))
        case .edhrec: EdhrecSheet(deckId: deckId)
        case .suggestions: DeckSuggestionsSheet(deckId: deckId)
        case .share: DeckShareSheet(deck: deck)
        case .card(let entry, let board): DeckCardDetailSheet(entry: entry, deckId: deckId, board: board)
        }
    }

    /// Jeden řádek nad kartami: Doporučení k veliteli z EDHREC (jen balíček s velitelem), Návrhy podle
    /// karet v balíčku (vždy) a zobrazení karet (jen když nějaké jsou).
    private func cardTools(_ deck: Deck) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if !deck.commander.isEmpty { edhrecLink }
            suggestionsLink
            if !deckEntries(deck).isEmpty { DeckCardLayoutMenu(layout: $cardsLayout) }
        }
    }

    private var suggestionsLink: some View {
        Button { sheet = .suggestions } label: {
            Label("Návrhy", systemImage: "wand.and.sparkles")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
        .tint(Color.kartickyHeading)
        .accessibilityHint("Karty, které se hodí k tomu, co v balíčku už máš, podle EDHREC")
    }

    private var credit: some View {
        ScryfallCredit()
    }

    @ToolbarContentBuilder
    private func toolbar(_ deck: Deck) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Přidat kartu", systemImage: "plus") { sheet = .search }
        }
        // V primární části: v sekundární ho iOS 26 schová do další nabídky „…“ (dvě ťuknutí).
        ToolbarItem(placement: .primaryAction) {
            Menu("Další", systemImage: "ellipsis") {
                Button("Vložit seznam karet", systemImage: "doc.on.clipboard") { sheet = .paste }
                Button("Sdílet balíček", systemImage: "square.and.arrow.up") { sheet = .share }
                Divider()
                if deck.kind == .online {
                    Button("Postavil jsem ho, mám ho doma", systemImage: "house") { confirmingBuilt = true }
                } else {
                    Button("Přesunout do online návrhů", systemImage: "cloud") { model.setDeckKind(deckId, to: .online) }
                }
                Button("Udělat kopii", systemImage: "plus.square.on.square") {
                    let copy = model.duplicateDeck(deckId)
                    copies += 1
                    openDeck(copy)
                }
                Button("Přejmenovat", systemImage: "pencil") {
                    newName = deck.name
                    renaming = true
                }
                Picker(selection: Binding(get: { deck.deckFormat }, set: { model.setDeckFormat(deckId, to: $0) })) {
                    ForEach(DeckFormat.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
                } label: {
                    Label("Formát", systemImage: "list.bullet.rectangle")
                }
                .pickerStyle(.menu)
                Divider()
                Button("Smazat balíček", systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
        }
    }

    /// Fyzický balíček, jehož karty ve sbírce chybí (přidané dřív, naskenované bez sbírky): jedním ťuknutím je zapsat.
    private func notInCollection(_ missing: [MissingCard]) -> some View {
        let count = missing.reduce(0) { $0 + $1.missing }
        return VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("\(cardsWord(count)) z balíčku není ve sbírce.")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .foregroundStyle(Color.kartickyWarning)
            .font(.subheadline.weight(.semibold))
            Button {
                model.addDeckToCollection(deckId)
                copies += 1
            } label: {
                Label("Zapsat do sbírky", systemImage: "square.grid.2x2")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.gold)
        }
        .padding(14)
        .gildedPanel(cornerRadius: 14)
    }

    // MARK: - Dlaždice

    private func tiles(_ deck: Deck, stats: DeckStats, missing: [MissingCard]) -> some View {
        let missingCount = missing.reduce(0) { $0 + $1.missing }
        let missingValue = missing.reduce(0.0) { $0 + (bestPrice($1.card) ?? 0) * Double($1.missing) }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { tileContent(deck, stats: stats, missingCount: missingCount, missingValue: missingValue) }
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) { tileContent(deck, stats: stats, missingCount: missingCount, missingValue: missingValue) }
        }
    }

    @ViewBuilder
    private func tileContent(_ deck: Deck, stats: DeckStats, missingCount: Int, missingValue: Double) -> some View {
        StatTile(value: Text(verbatim: "\(stats.total)/\(deck.deckFormat.targetCount)"), label: Text("karet"))
        StatTile(
            value: Text(stats.averageManaValue.map { $0.formatted(.number.precision(.fractionLength(0...2))) } ?? "–"),
            label: Text("průměr many")
        )
        if deck.kind == .physical {
            StatTile(value: Text("Mám doma"), tint: .kartickyPositive) {
                PriceText(deckValue(deck), showsChange: false)
            }
        } else {
        Button { sheet = .missing } label: {
            if missingCount > 0 {
                StatTile(value: Text(verbatim: "\(missingCount) chybí"), tint: .kartickyWarning) {
                    // Hvězda = do Chci (jako v nabídce karty); celé to říká nápověda tlačítka.
                    Label {
                        PriceText(missingValue, showsChange: false)
                    } icon: {
                        Image(systemName: "star")
                    }
                    .labelStyle(.titleAndIcon)
                }
            } else {
                StatTile(value: Text("Vše máš"), label: Text("ve sbírce"), tint: .kartickyPositive)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ukáže, co chybí ve sbírce, a přidá to do Chci")
        }
    }
}

// MARK: - Záložky

extension DeckDetailScreen {
    private var edhrecLink: some View {
        Button { sheet = .edhrec } label: {
            // Na úzkém displeji (SE) se celý název nevejde: kratší „K veliteli“ místo useknutého textu.
            ViewThatFits(in: .horizontal) {
                Label("Doporučení k veliteli", systemImage: "sparkles").fixedSize()
                Label("K veliteli", systemImage: "sparkles").fixedSize()
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
        .tint(Color.kartickyHeading)
        .accessibilityLabel("Doporučení k veliteli")
        .accessibilityHint("Karty, které hráči s tímhle velitelem hrají nejčastěji, podle EDHREC")
    }

    private var tabPicker: some View {
        Picker("Část balíčku", selection: $tab) {
            ForEach(DeckDetailTab.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
    }

    /// Stránka záložky: načte se až při prvním zobrazení, pak jen schovává.
    @ViewBuilder
    private func tabPage<Page: View>(_ page: DeckDetailTab, @ViewBuilder content: () -> Page) -> some View {
        let visible = tab == page
        if visible || visitedTabs.contains(page) {
            VStack(alignment: .leading, spacing: 18) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: visible ? nil : 0, alignment: .top)
                .clipped()
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
                .accessibilityHidden(!visible)
                .onAppear { if !visitedTabs.contains(page) { visitedTabs.insert(page) } }
        }
    }

    @ViewBuilder
    private func cardsTab(_ deck: Deck, missing: [MissingCard]) -> some View {
        if deck.kind == .physical, !missing.isEmpty { notInCollection(missing) }
        cardTools(deck)
        DeckCardList(
            deck: deck, layout: cardsLayout, open: { sheet = .card($0, $1) }, search: { sheet = .search }, paste: { sheet = .paste }
        )
    }

    @ViewBuilder
    private func analysisTab(_ deck: Deck, stats: DeckStats) -> some View {
        DeckCurvePanel(deck: deck, stats: stats)
        DeckAnalysisPanel(deck: deck)
        if !stats.types.isEmpty { DeckTypesPanel(stats: stats) }
    }

    @ViewBuilder
    private func playTab(_ deck: Deck) -> some View {
        let hasResults = matchStats.myStats.deck(MatchDeck(deck: deck).key) != nil
        let canSimulate = deck.deckFormat == .commander && !deck.main.isEmpty
        let canDuel = deck.deckFormat != .commander && deck.main.reduce(0, { $0 + $1.quantity }) >= 40
        if !deck.main.isEmpty {
            HubPanel {
                HubRow("Zkušební ruka", detail: "Zamíchej, lízni sedm karet a zkus pár tahů", systemImage: "hand.raised") {
                    sheet = .hand
                }
            }
        }
        DeckResultsPanel(deck: deck)
        if canSimulate { DeckBracketPanel(deck: deck) }
        if canSimulate, !deck.commander.isEmpty { DeckTunePanel(deck: deck) }
        if canDuel { DeckDuelPanel(deck: deck) }
        if canSimulate || canDuel, !headToHeadOpponents(for: deck, in: model.library.decks).isEmpty {
            DeckHeadToHeadPanel(deck: deck)
        }
        if !hasResults, !canSimulate, !canDuel {
            ContentUnavailableView {
                Label("Zatím žádné hry", systemImage: "trophy")
            } description: {
                Text("Odehrané hry s balíčkem se ukážou tady. Simulace her se objeví, až bude mít balíček aspoň 40 karet.")
            }
            .foregroundStyle(Color.kartickyLore)
        }
    }
}

/// Záložky detailu balíčku.
enum DeckDetailTab: CaseIterable, Hashable {
    case cards, analysis, play

    var title: LocalizedStringKey {
        switch self {
        case .cards: "Karty"
        case .analysis: "Rozbor"
        case .play: "Hraní"
        }
    }
}

#if DEBUG
#Preview("Atraxa") {
    NavigationStack { DeckDetailScreen(deckId: "atraxa") }.environment(AppModel.preview()).environment(StatsModel.preview())
}
#Preview("Atraxa · Hraní") {
    NavigationStack { DeckDetailScreen(deckId: "atraxa", tab: .play) }
        .environment(AppModel.preview()).environment(StatsModel.preview())
}
#Preview("Modern") {
    NavigationStack { DeckDetailScreen(deckId: "izzet") }.environment(AppModel.preview()).environment(StatsModel.preview())
}
#endif
