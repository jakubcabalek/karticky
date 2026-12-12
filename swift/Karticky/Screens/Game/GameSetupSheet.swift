import KartickyCore
import KartickyUI
import SwiftUI

/// Nastavení hry: nová hra (formát, počet hráčů, životy, pravidlo 21 zranění), jména a barvy
/// hráčů, den a noc, znovu od začátku a historie změn.
struct GameSetupSheet: View {
    @Environment(GameModel.self) private var model
    @Environment(AppModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    /// Sdílený stůl (v náhledech a snímcích chybí, sekce se pak neukáže).
    @Environment(SharedTable.self) private var sharedTable: SharedTable?
    @State private var sharing = false

    @State private var format: GameFormat? = .commander
    @State private var players = 4
    @State private var life = 40
    @State private var commander = true
    @State private var names: [String: String] = [:]
    @FocusState private var focusedName: String?
    @State private var confirmRestart = false

    var body: some View {
        NavigationStack {
            Form {
                ScreenHeader("Nastavení hry", lore: "Kdo sedí u stolu", compact: true)
                    .kartickyHeaderRow()
                if let sharedTable { sharedTableSection(sharedTable) }
                newGameSection
                playersSection
                tableSection
                rulesSection
                historySection
            }
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle("Nastavení hry")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { saveNames(); dismiss() } }
            }
            .sheet(isPresented: $sharing) {
                if let sharedTable { SharedTableSheet().environment(sharedTable) }
            }
            .onAppear(perform: loadDraft)
            // Jména se uloží i po stažení listu dolů, nejen přes Hotovo.
            .onDisappear(perform: saveNames)
        }
    }

    private func loadDraft() {
        let game = model.game
        format = game.format
        players = game.players.count
        life = game.startingLife
        commander = game.commander
        names = Dictionary(uniqueKeysWithValues: game.players.map { ($0.id, $0.name) })
    }

    // MARK: - Nová hra

    @ViewBuilder
    private var newGameSection: some View {
        Section {
            Picker("Formát", selection: $format) {
                ForEach(GameFormat.allCases, id: \.self) { format in
                    Text(verbatim: format.label).tag(Optional(format))
                }
                Text("Vlastní").tag(GameFormat?.none)
            }
            .onChange(of: format) { _, format in
                guard let format else { return }
                life = format.startingLife(players: players)
                commander = format.commanderDamage
            }
            Stepper(value: $players, in: 1...LifeGame.maxPlayers) {
                LabeledContent("Hráči", value: "\(players)")
            }
            // Brawl začíná na 25 ve dvou, na 30 ve více hráčích.
            .onChange(of: players) { _, players in
                if let format { life = format.startingLife(players: players) }
            }
            Stepper(value: $life, in: 1...999) {
                LabeledContent("Počáteční životy", value: "\(life)")
            }
            .onChange(of: life) { _, life in
                if let current = format, current.startingLife(players: players) != life { format = nil }
            }
            Toggle("21 zranění od velitele = prohra", isOn: $commander)
                .onChange(of: commander) { _, on in
                    if let current = format, current.commanderDamage != on { format = nil }
                }
        } header: {
            Ornament("Nová hra")
        }
        .kartickyRow()
        Section {
            Button {
                saveNames()
                model.newGame(players: players, startingLife: life, commander: commander, format: format)
                dismiss()
            } label: {
                Text("Začít novou hru").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(GoldButtonStyle())
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            Text("""
                Commander 40 životů, Brawl 25 (ve více hráčích 30, bez pravidla 21 zranění), ostatní 20. \
                Jména, barvy a balíčky hráčů zůstanou.
                """)
        }
    }

    // MARK: - Hráči

    private var playersSection: some View {
        Section {
            ForEach(model.game.players) { player in
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Jméno", text: nameBinding(player.id))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .focused($focusedName, equals: player.id)
                        .submitLabel(nextPlayer(after: player.id) == nil ? .done : .next)
                        .onSubmit {
                            saveNames()
                            focusedName = nextPlayer(after: player.id)
                        }
                    commanderPicker(player)
                    colorPicker(player)
                    SeatFields(
                        profileId: profileBinding(player.id),
                        name: nameBinding(player.id),
                        deck: deckBinding(player.id)
                    )
                    .font(.subheadline)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Ornament("Hráči")
        } footer: {
            Text("Vyber, u kterého panelu sedíš ty a s jakým balíčkem hraješ. Na konci hry se výsledek zapíše do Statistik.")
                + Text(" Velitele nabízím z tvých balíčků a legendární bytosti ze sbírky.")
                + Text(" Jeho ilustrace je pozadím panelu a barva panelu se řídí jeho barvami.")
        }
        .kartickyRow()
    }

    /// Kdo sedí u panelu (pro statistiky): mění se hned ve hře.
    private func profileBinding(_ id: String) -> Binding<String?> {
        Binding(
            get: { model.game.player(id)?.profileId },
            set: { value in model.change { $0.assign(id, profileId: value, deck: $0.player(id)?.deck) } }
        )
    }

    /// S jakým balíčkem hráč hraje (pro statistiky).
    private func deckBinding(_ id: String) -> Binding<MatchDeck?> {
        Binding(
            get: { model.game.player(id)?.deck },
            set: { value in
                // Můj balíček s velitelem: velitel se rovnou dá na panel (ilustrace a barva).
                let commander = value?.id.flatMap { deckId in library.library.decks.first { $0.id == deckId } }?.commander.first?.card
                model.change { game in
                    game.assign(id, profileId: game.player(id)?.profileId, deck: value)
                    if let commander {
                        game.setCommander(
                            id, name: commander.name, image: commander.imageNormal?.absoluteString,
                            color: playerColor(forIdentity: commander.colorIdentity)
                        )
                    }
                }
            }
        )
    }

    private func nameBinding(_ id: String) -> Binding<String> {
        Binding(get: { names[id] ?? "" }, set: { names[id] = $0 })
    }

    /// Return v jménu skočí na dalšího hráče, u posledního klávesnici zavře.
    private func nextPlayer(after id: String) -> String? {
        let ids = model.game.players.map(\.id)
        guard let index = ids.firstIndex(of: id), index + 1 < ids.count else { return nil }
        return ids[index + 1]
    }

    private func saveNames() {
        model.change { game in
            for (id, name) in names { game.rename(id, to: name) }
        }
    }

    /// Velitelé z balíčků a legendární bytosti ze sbírky, každý jednou.
    private var commanders: [CardPrinting] {
        let fromDecks = library.library.decks.flatMap { $0.commander.map(\.card) }
        let legends = library.library.collection.map(\.card).filter {
            $0.typeLine.contains("Legendary") && $0.typeLine.contains("Creature")
        }
        var seen = Set<String>()
        return (fromDecks + legends.sorted { $0.name < $1.name }).filter { seen.insert($0.name).inserted }
    }

    private func commanderPicker(_ player: LifePlayer) -> some View {
        Menu {
            Button("Bez velitele") {
                model.change { $0.setCommander(player.id, name: nil, image: nil, color: nil) }
            }
            ForEach(commanders, id: \.name) { card in
                Button(card.name) {
                    model.change {
                        $0.setCommander(
                            player.id, name: card.name, image: card.imageNormal?.absoluteString,
                            color: playerColor(forIdentity: card.colorIdentity)
                        )
                    }
                }
            }
        } label: {
            LabeledContent("Velitel") {
                Text(verbatim: player.commanderName ?? "Vybrat")
                    .foregroundStyle(player.commanderName == nil ? Color.kartickyMuted : Color.kartickyAccent)
            }
        }
        .disabled(commanders.isEmpty && player.commanderName == nil)
    }

    private func colorPicker(_ player: LifePlayer) -> some View {
        HStack(spacing: 10) {
            ForEach(PlayerColor.allCases, id: \.self) { color in
                Button {
                    model.change { $0.rename(player.id, to: player.name, color: color) }
                } label: {
                    Circle()
                        .fill(LinearGradient(colors: color.lifeGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 30, height: 30)
                        .overlay {
                            Circle().strokeBorder(Color.kartickyAccent, lineWidth: player.color == color ? 3 : 0).padding(-4)
                        }
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: color.label))
                .accessibilityAddTraits(player.color == color ? .isSelected : [])
            }
        }
    }

    // MARK: - Stůl

    private var tableSection: some View {
        Section {
            Picker("Den a noc", selection: dayNightBinding) {
                Text("Ani jedno").tag(DayNight?.none)
                Text("Den").tag(Optional(DayNight.day))
                Text("Noc").tag(Optional(DayNight.night))
            }
            Button("Znovu od začátku", role: .destructive) { confirmRestart = true }
                .confirmationDialog("Začít znovu se stejnými hráči?", isPresented: $confirmRestart, titleVisibility: .visible) {
                    Button("Znovu od začátku", role: .destructive) {
                        model.restart()
                        dismiss()
                    }
                }
        } footer: {
            Text("Den a noc ukáže slunce nebo měsíc v ovládání hry, ťuknutím se přepíná.")
                + Text(" Jakmile je jednou den nebo noc, hra se už nevrátí k „ani jedno“.")
        }
        .kartickyRow()
    }

    private var dayNightBinding: Binding<DayNight?> {
        Binding(get: { model.game.dayNight }, set: { value in model.change { $0.dayNight = value } })
    }
}

extension GameSetupSheet {
    // MARK: - Historie

    // MARK: - Sdílet stůl

    private func sharedTableSection(_ table: SharedTable) -> some View {
        Section {
            Button {
                sharing = true
            } label: {
                HStack {
                    Label("Sdílet stůl", systemImage: "dot.radiowaves.left.and.right")
                    Spacer(minLength: 8)
                    Text(verbatim: sharedTableStatus(table))
                        .font(.subheadline)
                        .foregroundStyle(table.isConnected ? Color.kartickyPositive : Color.kartickyMuted)
                }
            }
        } footer: {
            Text("Víc telefonů u stolu ukazuje stejné počítadlo: ťuknutí na jednom se ukáže všem.")
        }
        .kartickyRow()
    }

    private func sharedTableStatus(_ table: SharedTable) -> String {
        switch table.role {
        case .off: String(localized: "Vypnuto")
        case .hosting:
            if table.guests.isEmpty {
                String(localized: "Čeká na ostatní")
            } else {
                String(localized: "Připojeno telefonů: \(table.guests.count)")
            }
        case .joining: String(localized: "Připojuji se…")
        case .joined: String(localized: "Připojeno")
        }
    }

    private var historySection: some View {
        let game = model.game
        return Section {
            if game.history.isEmpty {
                Text("Zatím žádné změny.").foregroundStyle(Color.kartickyMuted)
            }
            ForEach(Array(game.history.prefix(30).enumerated()), id: \.offset) { _, change in
                HStack {
                    Text(verbatim: game.describe(change))
                    Spacer(minLength: 8)
                    if let date = parseISODate(change.at) {
                        Text(date, format: .dateTime.hour().minute()).foregroundStyle(Color.kartickyMuted).monospacedDigit()
                    }
                }
                .font(.subheadline)
            }
        } header: {
            Ornament("Historie")
        } footer: {
            if let start = parseISODate(game.startedAt) {
                Text("Hra začala \(start, format: .dateTime.day().month().hour().minute()).")
            }
        }
        .kartickyRow()
    }

    /// Spor u stolu: jak se vyhodnotí dvě karty, encyklopedie pojmů.
    var rulesSection: some View {
        Section {
            NavigationLink {
                CardInteractionScreen()
            } label: {
                Label("Jak se potkají dvě karty", systemImage: "arrow.left.arrow.right")
            }
            NavigationLink {
                RulesScreen()
            } label: {
                Label("Pravidla a encyklopedie", systemImage: "book.closed")
            }
        } header: {
            Ornament("Pravidla")
        }
        .kartickyRow()
    }
}

#if DEBUG
#Preview {
    Color.black.sheet(isPresented: .constant(true)) {
        GameSetupSheet().environment(GameModel.preview()).environment(StatsModel.preview()).environment(AppModel.preview())
    }
}
#endif
