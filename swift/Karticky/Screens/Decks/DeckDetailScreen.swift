import Charts
import KartickyCore
import KartickyUI
import SwiftUI

/// Detail balíčku (docs/redesign/Balicek.dc.html): hlavička v barvách velitele s jeho kartou,
/// dlaždice (počet karet, průměr many, co chybí a za kolik → do Chci), křivka many, typy,
/// legalita a karty po částech. Karty se přidávají hledáním ve Scryfallu nebo vložením seznamu.
struct DeckDetailScreen: View {
    let deckId: String
    /// Otevře jiný balíček v tomtéž zásobníku navigace (třeba právě udělanou kopii).
    var openDeck: (String) -> Void = { _ in }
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
                if deck.kind == .physical, !missing.isEmpty { notInCollection(missing) }
                results(deck)
                curve(deck, stats: stats)
                DeckAnalysisPanel(deck: deck)
                edhrecButton(deck)
                if !stats.types.isEmpty { types(stats) }
                cards(deck)
                credit
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        .navigationTitle(deck.name)
        .navigationBarTitleDisplayMode(.inline)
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
        case .card(let entry): DeckCardDetailSheet(entry: entry)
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
            }
        }
    }

    /// Doporučení k veliteli z EDHREC (jen balíček s velitelem).
    @ViewBuilder
    private func edhrecButton(_ deck: Deck) -> some View {
        if !deck.commander.isEmpty {
            edhrecLink
        }
    }

    private var edhrecLink: some View {
        Button { sheet = .edhrec } label: {
            Label("Doporučení k veliteli", systemImage: "sparkles")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(Color.kartickyAccent)
        .accessibilityHint("Karty, které hráči s tímhle velitelem hrají nejčastěji, podle EDHREC")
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
                Button("Zkopírovat seznam", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = deckToText(deck)
                    copies += 1
                }
                ShareLink(item: deckToText(deck), subject: Text(verbatim: deck.name)) {
                    Label("Sdílet seznam", systemImage: "square.and.arrow.up")
                }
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
                        colors: [Color(hex: 0xEBC57E), Color(hex: 0xB9873C)], startPoint: .top, endPoint: .bottom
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
        return VStack(alignment: .leading, spacing: 0) {
            Ornament(verbatim: "\(title) · \(count)").padding(.vertical, 6)
            ForEach(entries) { entry in
                DeckCardRow(
                    // Fyzický balíček máš celý doma, nic v něm nechybí.
                    entry: entry,
                    owned: model.deck(deckId)?.kind == .physical ? entry.quantity : copiesOf(model.library.collection, entry.card),
                    isCommander: board == .commander
                )
                .onTapGesture { sheet = .card(entry) }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Ukáže kartu a její text")
                .contextMenu { menu(entry, board: board) }
                if entry.id != entries.last?.id {
                    Divider().overlay(Color.kartickyGoldLine.opacity(0.4))
                }
            }
        }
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

/// Hodnota celého balíčku (velitel, balíček i sideboard) v EUR.
func deckValue(_ deck: Deck) -> Double {
    deckEntries(deck).reduce(0) { $0 + (entryPrice($1, .eur) ?? 0) * Double($1.quantity) }
}

/// Nejlepší známá cena karty v EUR (obyčejná, jinak foil).
func bestPrice(_ card: CardPrinting) -> Double? {
    card.prices.eur ?? card.prices.eurFoil
}

enum DeckSheet: Identifiable {
    case search, missing, hand, paste, edhrec
    case card(CardEntry)

    var id: String {
        switch self {
        case .search: "search"
        case .missing: "missing"
        case .hand: "hand"
        case .paste: "paste"
        case .edhrec: "edhrec"
        case .card(let entry): "card-\(entry.key)"
        }
    }
}

/// Hlavička balíčku: přechod barev velitele, jeho karta, formát a barvy, jméno v Cinzelu.
struct DeckHeader: View {
    let deck: Deck
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let summary = DeckSummary(deck: deck, collection: model.library.collection)
        let colorNames = summary.colors.isEmpty
            ? ManaColor.colorless.czechName : summary.colors.map(\.czechName).joined(separator: " + ")
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        let gradientColors: [ManaColor] = summary.colors.count == 1
            ? [summary.colors[0], summary.colors[0]]
            : summary.colors.isEmpty ? [.colorless, .colorless] : summary.colors
        layout {
            if let commander = summary.commander {
                CardImage(commander)
                    .frame(width: 96)
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 6)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "\(summary.format) · \(colorNames) · \(deck.kind.label)")
                    .font(.caption.weight(.bold))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.kartickyLore)
                Text(verbatim: deck.name)
                    .font(.cinzel(26, relativeTo: .title))
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                if !deck.commander.isEmpty {
                    Text("Velitel: \(deck.commander.map { $0.card.printedName ?? $0.card.name }.joined(separator: " a "))")
                        .font(.lore(17))
                        .foregroundStyle(Color.kartickyLore)
                }
                ManaDots(colors: summary.colors, size: 14)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .background(alignment: .top) {
            LinearGradient(
                colors: gradientColors.map { $0.color.opacity(0.3) },
                startPoint: .leading, endPoint: .trailing
            )
            .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
            .padding(.horizontal, -20)
            .padding(.top, -60)
            .accessibilityHidden(true)
        }
    }
}

/// Dlaždice s velkým číslem v Cinzelu a popiskem pod ním.
struct StatTile<Detail: View>: View {
    let value: Text
    var tint: Color = .kartickyHeading
    @ViewBuilder let detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            value
                .font(.cinzel(20, relativeTo: .title3))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            detail
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.kartickyMuted)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 72, maxHeight: .infinity, alignment: .leading)
        .gildedPanel(cornerRadius: 14)
        .accessibilityElement(children: .combine)
    }
}

extension StatTile where Detail == Text {
    init(value: Text, label: Text, tint: Color = .kartickyHeading) {
        self.init(value: value, tint: tint) { label }
    }
}

/// Řádek karty v balíčku: malá karta, počet, jméno, mana a typ; žlutě kolik chybí ve sbírce.
struct DeckCardRow: View {
    let entry: CardEntry
    let owned: Int
    var isCommander = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let card = CardSummary(entry: entry)
        HStack(spacing: 12) {
            CardImage(card).frame(width: typeSize.isAccessibilitySize ? 56 : 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if !isCommander {
                        Text(verbatim: "\(entry.quantity)×")
                            .monospacedDigit()
                            .foregroundStyle(Color.kartickyAccent)
                    }
                    Text(card.name)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
                .font(.body.weight(.semibold))
                HStack(spacing: 8) {
                    if !card.manaCost.isEmpty { ManaDots(cost: card.manaCost, size: 12) }
                    if owned < entry.quantity {
                        Label {
                            Text(owned == 0 ? "nemáš" : "máš \(owned) z \(entry.quantity)")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.kartickyWarning)
                    }
                }
            }
            Spacer(minLength: 8)
            PriceText(card.price, currency: card.currency, showsChange: false)
                .font(.subheadline)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Atraxa") {
    NavigationStack { DeckDetailScreen(deckId: "atraxa") }.environment(AppModel.preview()).environment(StatsModel.preview())
}
#Preview("Modern") {
    NavigationStack { DeckDetailScreen(deckId: "izzet") }.environment(AppModel.preview()).environment(StatsModel.preview())
}
#endif
