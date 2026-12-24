import KartickyCore
import KartickyUI
import SwiftUI

/// „Najdi výhru“: stůl (z fotky nebo ručně), karty v ruce a volná mana. Hledání (`WinFinder`) z nich
/// složí tahy, které hru ukončí ještě v tomhle tahu, ať soupeř zablokuje jakkoli. Hledá se jen
/// pro hráče na tahu proti jednomu soupeři a bez toho, co má soupeř v ruce.
struct WinFinderScreen: View {
    @State private var board: WinBoard
    @State private var addingTo: Int?
    @State private var addingToHand = false
    @State private var editing: Int?
    @State private var nextId: Int
    @State private var tableNote: String?
    @State private var handNote: String?
    @State private var search: Task<Void, Never>?
    @State private var plan: WinPlan?
    /// Výhra se nenašla; hodnota říká, jestli se prošlo všechno.
    @State private var missed: Bool?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Zadaný stůl drží rozcestník Hry, takže přežije návrat zpátky.
    @Binding private var saved: WinBoard?

    private static let emptyBoard = WinBoard(
        table: CombatBoard(players: [.init(name: "Ty", life: 40), .init(name: "Soupeř", life: 40)], pieces: [])
    )

    init(board: WinBoard? = nil, saved: Binding<WinBoard?> = .constant(nil)) {
        _saved = saved
        let start = board ?? saved.wrappedValue ?? Self.emptyBoard
        _board = State(initialValue: start)
        _nextId = State(initialValue: ((start.table.pieces.map(\.id) + start.hand.map(\.id)).max() ?? 0) + 1)
    }

    var body: some View {
        List {
            ScreenHeader("Najdi výhru", lore: "Dá se to dohrát hned?", compact: true)
                .kartickyHeaderRow()
            hand
            mana
            photo
            side(0, title: "Tvůj stůl")
            side(1, title: "Soupeřův stůl")
            action
            Text("Data o kartách: Scryfall. Nepočítá s tím, co má soupeř v ruce.")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .listRowBackground(Color.clear)
        }
        .kartickyList()
        .kartickyNavigationTitle("Najdi výhru")
        .toolbar(.visible, for: .navigationBar)
        .navigationDestination(item: $plan) { WinPlanScreen(plan: $0, board: board) }
        .onChange(of: board) {
            search?.cancel()
            search = nil
            missed = nil
            saved = board
        }
        .clearTableButton(isEmpty: board == Self.emptyBoard) {
            board = Self.emptyBoard
            tableNote = nil
            handNote = nil
        }
        .onDisappear {
            guard plan == nil else { return }
            search?.cancel()
            search = nil
        }
        .sheet(item: Binding(get: { addingTo.map { IntItem(value: $0) } }, set: { addingTo = $0?.value })) { item in
            InteractionCardPicker(title: item.value == 0 ? "Tvoje karta" : "Soupeřova karta") { card in
                add(card, to: item.value)
            }
        }
        .sheet(isPresented: $addingToHand) {
            InteractionCardPicker(title: "Karta v ruce") { addToHand([$0]) }
        }
        .sheet(item: Binding(get: { editing.map { IntItem(value: $0) } }, set: { editing = $0?.value })) { item in
            if let index = board.table.pieces.firstIndex(where: { $0.id == item.value }) {
                PieceEditor(
                    piece: $board.table.pieces[index],
                    hosts: board.table.pieces.filter { $0.id != item.value && $0.card.isCreatureCard }
                ) {
                    editing = nil
                    board.table.pieces.removeAll { $0.id == item.value || $0.attachedTo == item.value }
                }
            }
        }
    }

    // MARK: - Ruka a mana

    private var hand: some View {
        Section {
            HandPhotoButton { cards, missed in
                addToHand(cards)
                handNote = handSummary(read: cards.count, missed: missed)
            }
            .kartickyRow()
            ForEach(board.hand) { item in
                HStack(spacing: 12) {
                    handLayout {
                        CombatCardLabel(card: item.card, detail: item.card.typeLine)
                        if !item.card.manaCost.isEmpty { ManaDots(cost: item.card.manaCost, size: 14) }
                    }
                    Button("Odebrat z ruky", systemImage: "minus.circle") { board.hand.removeAll { $0.id == item.id } }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(Color.kartickyMuted)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .kartickyRow()
            }
            Button("Přidat kartu", systemImage: "plus") { addingToHand = true }
                .kartickyRow()
        } header: {
            Ornament("Z ruky")
        } footer: {
            if let handNote {
                Text(verbatim: handNote)
            } else {
                Text("Na fotku rozlož karty vedle sebe, ať se nepřekrývají.")
            }
        }
    }

    /// Ve velkém písmu je cena pod jménem, vedle něj by se jméno nevešlo.
    private var handLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private var mana: some View {
        Section {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: typeSize.isAccessibilitySize ? 1 : 2),
                spacing: 8
            ) {
                ForEach(WinBoard.manaSymbols, id: \.self) { symbol in
                    let count = board.mana[symbol] ?? 0
                    Stepper(value: Binding(get: { count }, set: { board.mana[symbol] = $0 }), in: 0...30) {
                        HStack(spacing: 6) {
                            ManaDots(cost: "{\(symbol)}", size: 20).accessibilityHidden(true)
                            Text(verbatim: "\(count)")
                                .monospacedDigit()
                                .foregroundStyle(count > 0 ? Color.kartickyHeading : Color.kartickyMuted)
                        }
                    }
                    .frame(minHeight: 44)
                    .accessibilityLabel(Self.manaName(symbol))
                    .accessibilityValue(Text(verbatim: "\(count)"))
                }
            }
            .padding(.vertical, 4)
            .kartickyRow()
            Toggle("Zemi už jsem tenhle tah zahrál", isOn: $board.landPlayed)
                .kartickyRow()
        } header: {
            Ornament("Volná mana")
        } footer: {
            Text("Kolik many dají tvoje odklepnuté země. Hvězdička je mana libovolné barvy. Země na stůl nepřidávej.")
        }
    }

    private func addToHand(_ cards: [CardPrinting]) {
        for card in cards {
            board.hand.append(.init(id: nextId, card: card))
            nextId += 1
        }
    }

    private func handSummary(read: Int, missed: Int) -> String {
        if read == 0 { return String(localized: "Na fotce jsem žádnou kartu nepřečetl. Přidej je ručně.") }
        let cards = "\(read) " + czechPlural(read, "karta", "karty", "karet")
        return missed == 0
            ? String(localized: "Přečteno: \(cards). Zkontroluj, jestli sedí.")
            : String(localized: "Přečteno: \(cards). Nepřečteno: \(missed), doplň je ručně.")
    }

    // MARK: - Stůl

    private var photo: some View {
        Section {
            TablePhotoButton(board: $board.table, firstId: { nextId }, done: { note in
                nextId = ((board.table.pieces.map(\.id) + board.hand.map(\.id)).max() ?? 0) + 1
                tableNote = note
            })
            .kartickyRow()
        } header: {
            Ornament("Ze stolu")
        } footer: {
            if let tableNote {
                Text(verbatim: tableNote + ". " + String(localized: "Zkontroluj stůl: ťuknutím na kartu ji opravíš nebo přesuneš."))
            } else {
                Text("Vyfoť stůl ze své strany: tvoje karty dole, soupeřovy naproti, tapnuté na šířku.")
            }
        }
    }

    private func side(_ seat: Int, title: LocalizedStringKey) -> some View {
        Section {
            Stepper(value: $board.table.players[seat].life, in: 1...999) {
                HStack {
                    Text("Životy")
                    Spacer()
                    Text(verbatim: "\(board.table.players[seat].life)").monospacedDigit().foregroundStyle(Color.kartickyHeading)
                }
            }
            .kartickyRow()
            ForEach(board.table.pieces.filter { $0.controller == seat }) { piece in
                Button { editing = piece.id } label: {
                    CombatCardLabel(card: piece.card, detail: piece.summary(in: board.table), tapped: piece.tapped)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Otevře úpravu karty")
                .kartickyRow()
            }
            Button("Přidat kartu", systemImage: "plus") { addingTo = seat }
                .kartickyRow()
        } header: {
            Ornament(title)
        }
    }

    private func add(_ card: CardPrinting, to seat: Int) {
        // Aura nebo vybavení: připnout k poslední bytosti toho hráče (jde změnit v úpravě).
        let attachable = card.typeLine.contains("Aura") || card.typeLine.contains("Equipment")
        let host = attachable ? board.table.pieces.last { $0.controller == seat && $0.card.isCreatureCard }?.id : nil
        board.table.pieces.append(.init(id: nextId, card: card, controller: seat, attachedTo: host))
        nextId += 1
    }

    // MARK: - Hledání

    @ViewBuilder private var action: some View {
        Section {
            Button(action: find) {
                HStack(spacing: 8) {
                    if search != nil { ProgressView().tint(Color.kartickyHeading) }
                    Label(search == nil ? "Najít výhru" : "Hledám výhru…", systemImage: "trophy")
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.gold)
            .disabled(search != nil || !canSearch)
            .listRowBackground(Color.clear)
        } footer: {
            if !canSearch { Text("Přidej aspoň jednu svou kartu na stůl nebo do ruky.") }
        }
        if let missed {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(missed ? "V tomhle tahu výhru nevidím" : "Výhru jsem nenašel")
                        .font(.headline)
                        .foregroundStyle(Color.kartickyHeading)
                    Text(missed
                        ? "Prošel jsem všechny tahy, které z těch karet umím přečíst. Neobvyklý text karty mi mohl uniknout."
                        : "Možností je moc a všechny jsem projít nestihl, takže tam výhra pořád být může.")
                        .font(.subheadline)
                        .foregroundStyle(Color.kartickyLore)
                }
                .padding(.vertical, 4)
            }
            .kartickyRow()
        }
    }

    private var canSearch: Bool { !board.hand.isEmpty || board.table.pieces.contains { $0.controller == 0 } }

    private func find() {
        missed = nil
        let board = board
        search = Task {
            let result = await WinFinder.find(board)
            guard !Task.isCancelled else { return }
            search = nil
            switch result {
            case .found(let found): plan = found
            case .notFound(let complete): missed = complete
            }
        }
    }
}

private extension WinFinderScreen {
    static func manaName(_ symbol: String) -> Text {
        switch symbol {
        case "W": Text("Bílá mana")
        case "U": Text("Modrá mana")
        case "B": Text("Černá mana")
        case "R": Text("Červená mana")
        case "G": Text("Zelená mana")
        case "C": Text("Bezbarvá mana")
        default: Text("Mana libovolné barvy")
        }
    }
}

#if DEBUG
extension WinBoard {
    /// Ukázka s vymyšlenými kartami: vrátit blokaře, zaútočit a po blocích zesílit.
    static var sample: WinBoard {
        func card(_ name: String, _ type: String, _ cost: String, _ text: String, _ size: (Int, Int)? = nil) -> CardPrinting {
            var json: [String: JSONValue] = [
                "id": .string(name.lowercased()), "name": .string(name), "typeLine": .string(type),
                "manaCost": .string(cost), "oracleText": .string(text), "set": .string("sample"), "setName": .string("Sample")
            ]
            if let size {
                json["power"] = .string("\(size.0)")
                json["toughness"] = .string("\(size.1)")
                json["keywords"] = .array([.string(text)])
            }
            return CardPrinting(json: json)
        }
        return WinBoard(
            table: CombatBoard(players: [.init(name: "Ty", life: 20), .init(name: "Soupeř", life: 15)], pieces: [
                .init(id: 1, card: card("Ember Drake", "Creature — Drake", "{4}{R}", "Flying", (5, 5)), controller: 0),
                .init(id: 2, card: card("Tusked Trampler", "Creature — Beast", "{4}{G}", "Trample", (6, 6)), controller: 0),
                .init(id: 3, card: card("Canopy Sentinel", "Creature — Spider", "{3}{G}", "Reach", (4, 4)), controller: 1)
            ]),
            hand: [
                .init(id: 4, card: card("Sudden Rage", "Instant", "{1}{R}", "Target creature gets +4/+0 until end of turn.")),
                .init(id: 5, card: card("Tide Recall", "Instant", "{U}", "Return target creature to its owner's hand."))
            ],
            mana: ["R": 2, "U": 1]
        )
    }

    /// Dva stejně silní útočníci a jeden blokař: co zahrát, záleží na bloku.
    static var sampleDependingOnBlocks: WinBoard {
        var board = sample
        board.table.players[1].life = 9
        board.table.pieces[1].card = board.table.pieces[0].card
        board.table.pieces[1].card.json["name"] = .string("Storm Drake")
        board.hand.removeLast()
        return board
    }
}

#Preview("Najdi výhru") {
    NavigationStack { WinFinderScreen(board: .sample) }
        .environment(AppModel.preview())
        .tint(.kartickyAccent)
}
#endif
