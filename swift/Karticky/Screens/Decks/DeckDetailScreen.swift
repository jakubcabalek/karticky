import Charts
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
            VStack(alignment: .leading, spacing: 18) {
                DeckHeader(deck: deck)
                tiles(deck, stats: stats, missing: missing)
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
        .kartickyScreenBackground()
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

    /// Jak se s balíčkem hraje (Statistiky): hry, výhry proti průměru u stolu, posledních 10 her.
    @ViewBuilder
    private func results(_ deck: Deck) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        if let result = matchStats.myStats.deck(MatchDeck(deck: deck).key) {
            VStack(alignment: .leading, spacing: 10) {
                Ornament("Ve hře")
                layout {
                    StatTile(value: Text(verbatim: "\(result.record.games)"), label: Text("odehraných her"))
                    StatTile(
                        value: Text(verbatim: percent(result.record.winRate)), label: Text("výher (\(result.record.wins))"),
                        tint: result.record.performance >= 1 ? .kartickyPositive : .kartickyHeading
                    )
                    StatTile(value: Text(verbatim: percent(result.record.expectedRate)), label: Text("průměr u stolu"))
                }
                WinBar(record: result.record)
                FormDots(form: result.form)
                DeckMatchHistory(
                    playerKey: matchStats.profile.playerKey, deckKey: result.deck.key, matches: matchStats.data.matches
                )
            }
        }
    }

    /// Doporučení k veliteli z EDHREC (jen balíček s velitelem) a Návrhy podle karet v balíčku (vždy).
    @ViewBuilder
    private func edhrecButton(_ deck: Deck) -> some View {
        if !deck.commander.isEmpty {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            // Návrhy jen tak široké, jak potřebují; zbytek řádku má delší „Doporučení k veliteli“.
            layout {
                edhrecLink
                suggestionsLink.fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            }
        } else {
            suggestionsLink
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
        Text("Data o kartách: Scryfall")
            .font(.footnote)
            .foregroundStyle(Color.kartickyMuted)
            .frame(maxWidth: .infinity)
    }

    @ToolbarContentBuilder
    private func toolbar(_ deck: Deck) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Přidat kartu", systemImage: "plus") { sheet = .search }
        }
        // V primární části: v sekundární ho iOS 26 schová do další nabídky „…“ (dvě ťuknutí).
        ToolbarItem(placement: .primaryAction) {
            Menu("Další", systemImage: "ellipsis") {
                Button("Zkušební ruka", systemImage: "hand.raised") { sheet = .hand }
                    .disabled(deck.main.isEmpty)
                Button("Vložit seznam karet", systemImage: "doc.on.clipboard") { sheet = .paste }
                if !deck.commander.isEmpty {
                    Button("Doporučení k veliteli", systemImage: "sparkles") { sheet = .edhrec }
                }
                Button("Hodí se k balíčku", systemImage: "wand.and.sparkles") { sheet = .suggestions }
                Button("Zkopírovat seznam", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = deckToText(deck)
                    copies += 1
                }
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
        edhrecButton(deck)
        if !(deck.commander.isEmpty && deck.main.isEmpty && deck.sideboard.isEmpty) {
            DeckCardLayoutMenu(layout: $cardsLayout)
        }
        cards(deck)
    }

    @ViewBuilder
    private func analysisTab(_ deck: Deck, stats: DeckStats) -> some View {
        curve(deck, stats: stats)
        DeckAnalysisPanel(deck: deck)
        if !stats.types.isEmpty { types(stats) }
    }

    @ViewBuilder
    private func playTab(_ deck: Deck) -> some View {
        let hasResults = matchStats.myStats.deck(MatchDeck(deck: deck).key) != nil
        let canSimulate = deck.deckFormat == .commander && !deck.main.isEmpty
        let canDuel = deck.deckFormat != .commander && deck.main.reduce(0, { $0 + $1.quantity }) >= 40
        results(deck)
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

// MARK: - Křivka many a typy

extension DeckDetailScreen {

    private func curve(_ deck: Deck, stats: DeckStats) -> some View {
        let problems = deckProblems(deck)
        let labels = ["0", "1", "2", "3", "4", "5", "6", "7+"]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Křivka many")
                    .font(.cinzel(17, relativeTo: .headline))
                    .foregroundStyle(Color.kartickyHeading)
                Spacer()
                legality(deck, problems: problems)
            }
            Chart(Array(stats.curve.enumerated()), id: \.offset) { item in
                BarMark(x: .value("Mana", labels[item.offset]), y: .value("Karet", item.element), width: .ratio(0.62))
                    .foregroundStyle(LinearGradient(
                        colors: [.kartickyAccentBright, .kartickyAccentFill], startPoint: .top, endPoint: .bottom
                    ))
                    .cornerRadius(4)
                    .annotation(position: .top, spacing: 3) {
                        if item.element > 0 {
                            Text(verbatim: "\(item.element)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.kartickyMuted)
                        }
                    }
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel().foregroundStyle(Color.kartickyMuted)
                }
            }
            .frame(height: 120)
            .accessibilityLabel("Počet karet podle many")
            .accessibilityValue(Text(verbatim: zip(labels, stats.curve).map { "\($0): \($1)" }.joined(separator: ", ")))
            if stats.unknown > 0 {
                Text("\(stats.unknown) karet nemá hodnotu many (uložené dřív); spočítají se po obnovení cen.")
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
            }
            if !problems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.kartickyWarning)
                    }
                }
            }
        }
        .padding(16)
        .gildedPanel()
    }

    @ViewBuilder
    private func legality(_ deck: Deck, problems: [String]) -> some View {
        if deck.deckFormat == .casual {
            Text("Bez pravidel")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyMuted)
        } else if problems.isEmpty {
            Label { Text("Legální pro \(deck.deckFormat.label)") } icon: { Image(systemName: "checkmark.seal.fill") }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyPositive)
        } else {
            Label { Text("\(problems.count)× nesedí pravidla") } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyWarning)
        }
    }

    private func types(_ stats: DeckStats) -> some View {
        VStack(spacing: 0) {
            ForEach(stats.types, id: \.type) { item in
                HStack {
                    Text(verbatim: deckTypeNames[item.type] ?? item.type)
                    Spacer()
                    Text(verbatim: "\(item.count)")
                        .monospacedDigit()
                        .foregroundStyle(Color.kartickyPrice)
                }
                .font(.body.weight(.medium))
                .padding(.vertical, 10)
                if item.type != stats.types.last?.type {
                    Divider().overlay(Color.kartickyGoldLine.opacity(0.5))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .gildedPanel()
    }

}

// MARK: - Karty

extension DeckDetailScreen {

    @ViewBuilder
    private func cards(_ deck: Deck) -> some View {
        if deck.commander.isEmpty && deck.main.isEmpty && deck.sideboard.isEmpty {
            ContentUnavailableView {
                Label("Balíček je prázdný", systemImage: "rectangle.portrait.on.rectangle.portrait")
            } description: {
                Text(deck.deckFormat == .commander
                     ? "Začni velitelem: hledej legendární bytost a dej „Jako velitel“."
                     : "Přidej karty hledáním nebo vlož seznam karet.")
            } actions: {
                Button("Přidat kartu") { sheet = .search }.buttonStyle(.gold)
                Button("Vložit seznam karet") { sheet = .paste }
            }
            .foregroundStyle(Color.kartickyLore)
        } else {
            if !deck.commander.isEmpty {
                section(deck.commander.count > 1 ? "Velitelé" : "Velitel", deck.commander, board: .commander)
            }
            ForEach(groupedByType(deck.main), id: \.title) { group in
                section(group.title, group.entries, board: .main)
            }
            if !deck.sideboard.isEmpty {
                section("Sideboard", deck.sideboard, board: .sideboard)
            }
        }
    }

    private func section(_ title: String, _ entries: [CardEntry], board: DeckBoard) -> some View {
        let count = entries.reduce(0) { $0 + $1.quantity }
        // Bez Lazy stacků: několik líných seznamů pod sebou uvnitř VStacku ve ScrollView odhaduje
        // výšku řádků, které ještě nevykreslil, a při posouvání se obsah přepočítal a hodil zpátky
        // nahoru (hlášeno testerem: „nenechá mě sjet k zemím“). Balíček má nejvýš ~100 karet,
        // obrázky se načítají až po zobrazení, takže obyčejný VStack/Grid stačí.
        return VStack(alignment: .leading, spacing: 0) {
            Ornament(verbatim: "\(title) · \(count)").padding(.vertical, 6)
            if cardsLayout == .images {
                // Řady po dvou (při velkém písmu po jedné) ze stejně širokých sloupců jako dřív
                // v LazyVGridu: `Grid` by sloupce měřil podle obsahu a druhý by přetekl displej.
                let columns = gridColumns
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(stride(from: 0, to: entries.count, by: columns)), id: \.self) { start in
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(entries[start..<min(start + columns, entries.count)]) { entry in
                                DeckCardTile(entry: entry, owned: owned(entry), isCommander: board == .commander)
                                    .modifier(actions(entry, board: board))
                                    .frame(maxWidth: .infinity, alignment: .top)
                            }
                            // Poslední neúplná řada: prázdné místo, ať karta nezabere celou šířku.
                            ForEach(0..<(start + columns - min(start + columns, entries.count)), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: cardsLayout == .art ? 8 : 0) {
                    ForEach(entries) { entry in
                        row(entry, board: board).modifier(actions(entry, board: board))
                        if cardsLayout == .list, entry.id != entries.last?.id {
                            Divider().overlay(Color.kartickyGoldLine.opacity(0.4))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: CardEntry, board: DeckBoard) -> some View {
        switch cardsLayout {
        case .art: DeckCardArtRow(entry: entry, owned: owned(entry), isCommander: board == .commander)
        case .text: DeckCardTextRow(entry: entry, owned: owned(entry), isCommander: board == .commander)
        case .list, .images: DeckCardRow(entry: entry, owned: owned(entry), isCommander: board == .commander)
        }
    }

    private func actions(_ entry: CardEntry, board: DeckBoard) -> DeckCardActions<some View> {
        DeckCardActions(open: { sheet = .card(entry, board) }, menu: { menu(entry, board: board) })
    }

    /// Dva velké obrázky vedle sebe, při velkém písmu jeden.
    private var gridColumns: Int { typeSize.isAccessibilitySize ? 1 : 2 }

    /// Fyzický balíček máš celý doma, nic v něm nechybí.
    private func owned(_ entry: CardEntry) -> Int {
        model.deck(deckId)?.kind == .physical ? entry.quantity : copiesOf(model.library.collection, entry.card)
    }

    @ViewBuilder
    private func menu(_ entry: CardEntry, board: DeckBoard) -> some View {
        if board != .commander {
            Button("Přidat kus", systemImage: "plus") {
                model.setDeckQuantity(entry.key, in: board, of: deckId, to: entry.quantity + 1)
            }
            Button("Ubrat kus", systemImage: "minus") {
                model.setDeckQuantity(entry.key, in: board, of: deckId, to: entry.quantity - 1)
            }
        }
        let canLead = entry.card.typeLine.contains("Legendary") || (entry.card.oracleText ?? "").contains("can be your commander")
        if board != .commander, canLead {
            Button("Udělat velitelem", systemImage: "crown") {
                model.moveDeckEntry(entry.key, from: board, to: .commander, of: deckId)
            }
        }
        if board == .main {
            Button("Do sideboardu", systemImage: "arrow.turn.down.right") {
                model.moveDeckEntry(entry.key, from: .main, to: .sideboard, of: deckId)
            }
        } else {
            Button("Do balíčku", systemImage: "arrow.turn.up.left") { model.moveDeckEntry(entry.key, from: board, to: .main, of: deckId) }
        }
        if copiesOf(model.library.collection, entry.card) < entry.quantity {
            Button("Do Chci", systemImage: "star") { model.add(entry.card, to: .wishlist, quantity: entry.quantity) }
        }
        Divider()
        Button("Odebrat z balíčku", systemImage: "trash", role: .destructive) {
            model.setDeckQuantity(entry.key, in: board, of: deckId, to: 0)
        }
    }

    /// Karty balíčku po typech v pořadí statistiky; co nemá známý typ, je v „Ostatní“.
    private func groupedByType(_ entries: [CardEntry]) -> [(title: String, entries: [CardEntry])] {
        var groups: [String: [CardEntry]] = [:]
        for entry in entries {
            let type = deckCardTypes.first { deckTypeMatches(entry, $0) } ?? "Other"
            groups[type, default: []].append(entry)
        }
        return (deckCardTypes + ["Other"]).compactMap { type in
            guard let items = groups[type] else { return nil }
            let sorted = items.sorted { ($0.card.cmc ?? 0, $0.card.name) < ($1.card.cmc ?? 0, $1.card.name) }
            return (deckTypeNames[type] ?? "Ostatní", sorted)
        }
    }

    /// Typ pro skupinu: zem jen u čistých zemí (Dryad Arbor je tvor), jinak první typ z pořadí.
    private func deckTypeMatches(_ entry: CardEntry, _ type: String) -> Bool {
        let front = entry.card.typeLine.components(separatedBy: " // ")[0]
        let words = front.split(whereSeparator: { !$0.isLetter }).map(String.init)
        return words.contains(type)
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
