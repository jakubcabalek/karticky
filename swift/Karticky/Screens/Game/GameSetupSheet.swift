import KartickyCore
import KartickyUI
import SwiftUI

/// Nastavení hry: nová hra (formát, počet hráčů, životy, pravidlo 21 zranění), přehled
/// hráčů (`PlayerSetupScreen`), den a noc, znovu od začátku a historie změn.
struct GameSetupSheet: View {
    @Environment(GameModel.self) private var model
    @Environment(StatsModel.self) private var stats
    @Environment(\.dismiss) private var dismiss
    /// Sdílený stůl (v náhledech a snímcích chybí, sekce se pak neukáže).
    @Environment(SharedTable.self) private var sharedTable: SharedTable?
    @AppStorage(TableSeatings.storageKey) private var seatings = TableSeatings()
    @State private var sharing = false

    @State private var format: GameFormat? = .commander
    @State private var players = 4
    @State private var life = 40
    @State private var commander = true
    @State private var confirmRestart = false
    @State private var draftLoaded = false

    var body: some View {
        NavigationStack {
            Form {
                ScreenHeader("Nastavení hry", lore: "Kdo sedí u stolu", compact: true)
                    .kartickyHeaderRow()
                if let sharedTable { sharedTableSection(sharedTable) }
                playersSection
                GameTimerSection()
                newGameSection
                tableSection
                rulesSection
                historySection
            }
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle("Nastavení hry")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } }
            }
            .sheet(isPresented: $sharing) {
                if let sharedTable { SharedTableSheet().environment(sharedTable) }
            }
            .onAppear(perform: loadDraft)
        }
    }

    /// Jen poprvé: návrat ze stránky hráče nesmí zahodit rozepsanou novou hru.
    private func loadDraft() {
        guard !draftLoaded else { return }
        draftLoaded = true
        let game = model.game
        format = game.format
        players = game.players.count
        life = game.startingLife
        commander = game.commander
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
                LabeledContent("Počet hráčů", value: "\(players)")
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
                Hráči a jejich balíčky zůstanou.
                """)
        }
    }

    // MARK: - Hráči

    /// Jeden řádek na hráče; jméno, balíček a vzhled panelu se mění na jeho stránce.
    private var playersSection: some View {
        Section {
            ForEach(model.game.players) { player in
                NavigationLink {
                    PlayerSetupScreen(playerId: player.id)
                } label: {
                    PlayerSetupRow(player: player, isMe: player.profileId == stats.profile.id)
                }
            }
            if model.game.players.count > 1 {
                NavigationLink {
                    TableLayoutScreen()
                } label: {
                    TableLayoutRow(
                        seating: tableSeating(
                            seatings, players: model.game.players.count, shared: sharedTable?.isActive == true
                        ),
                        me: model.game.myIndex(profileId: stats.profile.id)
                    )
                }
            }
        } header: {
            Ornament("Hráči u stolu")
        } footer: {
            Text("Ťukni na hráče a nastav, kdo to je a s čím hraje. Výsledek hry se pak zapíše do Statistik.")
        }
        .kartickyRow()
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
