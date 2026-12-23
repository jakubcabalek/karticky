import KartickyCore
import KartickyUI
import SwiftUI

/// „Kdo dneska vyhraje?“: engine odehraje hry s balíčky u stolu, ukáže šance všech hráčů,
/// každý si tipne vítěze a hra začne. Výsledek i tipy se pak zapíšou do Statistik a Kroniky party.
struct TableOddsScreen: View {
    let odds: TableOddsModel
    /// Hra je založená, otevři počítadlo.
    let onStart: () -> Void

    @Environment(GameModel.self) private var model
    @Environment(StatsModel.self) private var stats
    @Environment(AppModel.self) private var library
    @State private var editing: EditedSeat?
    @State private var confirmsStart = false

    struct EditedSeat: Identifiable {
        let id: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader("Kdo dneska vyhraje?", lore: "Kurzy před hrou", compact: true)
                chances
                tips
                chronicle
                method
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Kurzy stolu")
        .toolbar(.visible, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) { startButton }
        // Lišta záložek leží přes obsah: tlačítko dole musí být nad ní.
        .safeAreaPadding(.bottom, AppTabBar.height)
        .contentMargins(.bottom, 0, for: .scrollContent)
        .onAppear { odds.adopt(model.game) }
        .task(id: odds.key) {
            await odds.run(library: library.library.decks, friends: stats.friends, matches: stats.data.matches)
        }
        .sheet(item: $editing) { seat in
            OddsSeatSheet(odds: odds, playerId: seat.id)
        }
    }

    private var players: [LifePlayer] { odds.draft.players }

    // MARK: - Šance

    private var chances: some View {
        GildedPanel(double: true, padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                let percents = odds.percents
                ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
                    Button { editing = EditedSeat(id: player.id) } label: {
                        OddsRow(
                            player: player, percent: odds.hasOdds ? percents[index] : nil, chance: odds.chances[index],
                            deck: deckLine(index)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Vybere hráče a balíček")
                }
                .animation(.snappy, value: odds.chances)
                progress
                Stepper(value: Binding(get: { players.count }, set: { odds.setPlayers($0) }), in: 2...LifeGame.maxPlayers) {
                    Text("Hráčů u stolu: \(players.count)").font(.subheadline).foregroundStyle(Color.kartickyHeading)
                }
            }
        }
    }

    private func deckLine(_ index: Int) -> String {
        guard let deck = players[index].deck else { return String(localized: "Vyber balíček") }
        return odds.known[index] ? deck.name : String(localized: "\(deck.name) · neznám karty")
    }

    @ViewBuilder
    private var progress: some View {
        if odds.isDone {
            Text(verbatim: String(localized: "Odehráno nanečisto: \(gamesCount(odds.tally.games))"))
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
        } else {
            HStack(spacing: 10) {
                ProgressView()
                Text(verbatim: odds.tally.games == 0
                    ? String(localized: "Míchám balíčky…")
                    : String(localized: "Hraju nanečisto: \(odds.tally.games) z \(gamesWord(TableOddsModel.targetGames))"))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.kartickyMuted)
            }
        }
    }

    // MARK: - Tipy

    private var tips: some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Tipni si")
            GildedPanel(padding: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
                        TipRow(players: players, seat: index, tip: odds.tips[index]) { odds.setTip(index, $0) }
                            .accessibilityLabel(Text(verbatim: "\(player.name), tip"))
                    }
                }
            }
        }
    }

    // MARK: - Kronika party

    @ViewBuilder
    private var chronicle: some View {
        let chronicle = OddsChronicle(stats.data.matches)
        if chronicle.record.games > 0 {
            VStack(alignment: .leading, spacing: 10) {
                Ornament("Kronika party")
                GildedPanel(padding: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        if let upset = chronicle.upset {
                            fact("Největší překvapení", value: percent(upset.chance), detail: upsetLine(upset))
                        }
                        let best = chronicle.bestTipsters
                        if let first = best.first {
                            fact(
                                best.count == 1 ? "Nejlepší tipér" : "Nejlepší tipéři", value: "\(first.hits) z \(first.tips)",
                                detail: best.map(\.name).joined(separator: ", ")
                            )
                        }
                        fact(
                            "Favorit vyhrál", value: "\(chronicle.record.favouriteWins) z \(chronicle.record.games)",
                            detail: String(localized: "Podle kurzů měl asi \(expectedWins(chronicle.record))×")
                        )
                    }
                }
            }
        }
    }

    /// Po pár hrách je to zlomek výhry, tak s desetinou („0,3×“), jinak by tu stálo „0×“.
    private func expectedWins(_ record: OddsRecord) -> String {
        record.expectedFavouriteWins.formatted(
            .number.precision(.fractionLength(record.games < 10 ? 1 : 0)).locale(Locale(identifier: "cs_CZ"))
        )
    }

    private func upsetLine(_ upset: OddsUpset) -> String {
        [upset.name, upset.deck].compactMap { $0 }.joined(separator: " · ")
    }

    private func fact(_ title: LocalizedStringKey, value: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                Text(verbatim: detail).font(.caption).foregroundStyle(Color.kartickyMuted)
            }
            Spacer(minLength: 8)
            Text(verbatim: value)
                .font(.display(20, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(Color.kartickyPrice)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Jak se to počítá

    private var method: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: odds.realGames > 0
                ? String(localized: "Kurzy jsou ze simulace a z vašich zapsaných her (\(odds.realGames)).")
                : String(localized: "Kurzy jsou zatím jen ze simulace. S každou zapsanou hrou se přizpůsobí tomu, jak hrajete vy."))
            if odds.known.contains(false) {
                Text("""
                    Za balíček, u kterého neznám karty, hraje náhodný hotový balíček. Karty kamaráda dostanu \
                    po synchronizaci v Partě, hostovi jde vybrat hotový balíček.
                    """)
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.kartickyMuted)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Začít

    private var startButton: some View {
        Button {
            if model.game.history.isEmpty || model.game.winner != nil { start() } else { confirmsStart = true }
        } label: {
            Text("Začít hru").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.gold)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background {
            // Obsah pod tlačítkem mizí do pozadí stejně jako pod spodní lištou.
            let background = Color.kartickyBackground
            LinearGradient(
                stops: [.init(color: background.opacity(0), location: 0), .init(color: background, location: 0.35)],
                startPoint: .top, endPoint: .bottom
            )
            .padding(.top, -20)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .confirmationDialog("Máš rozehranou hru. Začít novou?", isPresented: $confirmsStart, titleVisibility: .visible) {
            Button("Zahodit rozehranou a začít", role: .destructive, action: start)
        }
    }

    private func start() {
        odds.start(in: model)
        onStart()
    }
}

// MARK: - Řádky

/// Hráč, balíček, šance a pruh v barvě jeho panelu.
private struct OddsRow: View {
    let player: LifePlayer
    /// Nil = ještě není odehráno dost her.
    let percent: Int?
    let chance: Double
    let deck: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: player.name).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                    Text(verbatim: deck).font(.caption).foregroundStyle(Color.kartickyMuted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(verbatim: percent.map { "\($0) %" } ?? "–")
                    .font(.display(24, relativeTo: .title2))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(1)
                    .fixedSize()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.kartickyMuted.opacity(0.2))
                    Capsule()
                        .fill(player.color.swatch)
                        .frame(width: percent == nil ? 0 : max(8, proxy.size.width * chance))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// „Tomáš věří: Bára“ s výběrem hráče.
private struct TipRow: View {
    let players: [LifePlayer]
    let seat: Int
    let tip: Int?
    let choose: (Int?) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Menu {
            ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
                Button { choose(index) } label: {
                    let name = index == seat ? String(localized: "\(player.name) (věří si)") : player.name
                    if tip == index { Label(name, systemImage: "checkmark") } else { Text(verbatim: name) }
                }
            }
            if tip != nil {
                Divider()
                Button("Bez tipu", role: .destructive) { choose(nil) }
            }
        } label: {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text(verbatim: players[seat].name).foregroundStyle(Color.kartickyHeading)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                HStack(spacing: 6) {
                    if let tip { Circle().fill(players[tip].color.swatch).frame(width: 10, height: 10) }
                    Text(verbatim: value).foregroundStyle(tip == nil ? Color.kartickyMuted : Color.kartickyAccent)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.kartickyMuted)
                }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityValue(Text(verbatim: value))
    }

    private var value: String {
        guard let tip else { return String(localized: "Komu věříš?") }
        return tip == seat ? String(localized: "Věří si") : players[tip].name
    }
}

// MARK: - Kdo a s čím

/// Hráč u stolu: kdo to je a s jakým balíčkem hraje. Host může mít půjčený můj nebo hotový balíček.
private struct OddsSeatSheet: View {
    let odds: TableOddsModel
    let playerId: String
    @Environment(AppModel.self) private var library
    @Environment(StatsModel.self) private var stats
    @Environment(\.dismiss) private var dismiss

    private var player: LifePlayer? { odds.draft.player(playerId) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Jméno", text: name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                    SeatFields(profileId: profile, name: name, deck: deck)
                } header: {
                    Ornament("Hráč")
                }
                .kartickyRow()
                if player?.profileId != stats.profile.id {
                    Section {
                        ForEach(library.library.decks.filter(isSimulable)) { option in
                            choice(MatchDeck(deck: option))
                        }
                        NavigationLink("Hotový balíček (precon)") {
                            PreconPicker { choose($0) }
                        }
                    } header: {
                        Ornament("Půjčený nebo hotový balíček")
                    }
                    .kartickyRow()
                }
            }
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle("Hráč a balíček")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } }
            }
        }
    }

    private func choice(_ option: MatchDeck) -> some View {
        Button { choose(option) } label: {
            HStack {
                Text(verbatim: option.name).foregroundStyle(Color.kartickyHeading)
                Spacer(minLength: 8)
                if player?.deck?.key == option.key { Image(systemName: "checkmark").foregroundStyle(Color.kartickyAccent) }
            }
        }
    }

    private func choose(_ option: MatchDeck) {
        deck.wrappedValue = option
        dismiss()
    }

    private var name: Binding<String> {
        Binding(get: { player?.name ?? "" }, set: { value in odds.edit { $0.rename(playerId, to: value) } })
    }

    private var profile: Binding<String?> {
        Binding(
            get: { player?.profileId },
            set: { value in odds.edit { $0.assign(playerId, profileId: value, deck: $0.player(playerId)?.deck) } }
        )
    }

    private var deck: Binding<MatchDeck?> {
        Binding(
            get: { player?.deck },
            set: { value in
                let commander = value?.id.flatMap { id in library.library.decks.first { $0.id == id } }?.commander.first?.card
                odds.edit { game in
                    game.assign(playerId, profileId: game.player(playerId)?.profileId, deck: value)
                    if let commander {
                        game.setCommander(
                            playerId, name: commander.name, image: commander.imageNormal?.absoluteString,
                            color: playerColor(forIdentity: commander.colorIdentity)
                        )
                    }
                }
            }
        )
    }
}

/// Oficiální hotové Commander balíčky, které má simulace přibalené, od nejnovějšího.
private struct PreconPicker: View {
    let choose: (MatchDeck) -> Void
    @State private var query = ""

    private var decks: [OpponentDeck] {
        let all = Array(OpponentDecks.all.reversed())
        guard !query.isEmpty else { return all }
        return all.filter { deck in
            ([deck.name, deck.set] + deck.commanderNames).contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        List(decks) { option in
            Button { choose(MatchDeck(deck: option.deck)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: option.name).foregroundStyle(Color.kartickyHeading)
                    Text(verbatim: "\(option.commanderNames.joined(separator: " a ")) · \(option.released.prefix(4))")
                        .font(.caption)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
            .kartickyRow()
        }
        .kartickyList()
        .searchable(text: $query, prompt: "Balíček nebo velitel")
        .scrollDismissesKeyboard(.interactively)
        .kartickyNavigationTitle("Hotové balíčky")
    }
}

#if DEBUG
#Preview {
    NavigationStack { TableOddsScreen(odds: .preview()) {} }
        .environment(GameModel.preview()).environment(StatsModel.preview()).environment(AppModel.preview())
}
#endif
