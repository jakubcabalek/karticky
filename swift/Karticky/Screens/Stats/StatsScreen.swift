import KartickyCore
import KartickyUI
import SwiftUI

/// Statistiky her: jak se mi daří celkově a s každým balíčkem, rozbor (co jde, co ne, kdo mě
/// poráží), žebříček party a odehrané hry. Hry se zapisují samy na konci Hry, nebo ručně.
struct StatsScreen: View {
    @Environment(StatsModel.self) private var stats
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: StatsSheet?
    @State private var deleting: MatchRecord?
    /// Průběhy her pro film (v některých náhledech chybí).
    @Environment(GameModel.self) private var game: GameModel?
    @State private var film: OpenFilm?

    enum StatsSheet: Identifiable {
        case record, party
        var id: Self { self }
    }

    var body: some View {
        let mine = stats.myStats
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader("Statistiky", lore: "Kronika tvých bitev") {
                    Button { sheet = .party } label: {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(QuietButtonStyle(cornerRadius: 22, horizontalPadding: 0))
                    .accessibilityLabel("Parta")
                }
                if mine.overall.games == 0 {
                    empty
                } else {
                    overview(mine)
                    insights(mine)
                    decks(mine)
                    opponents(mine)
                    StatsBreakdowns(playerKey: stats.profile.playerKey, matches: stats.data.matches)
                }
                party
                history
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Statistiky")
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Zapsat hru", systemImage: "plus") { sheet = .record }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .record: RecordMatchSheet()
            case .party: PartyScreen()
            }
        }
        .confirmationDialog("Smazat hru?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { match in
            Button("Smazat hru", role: .destructive) { stats.delete(match.id) }
        } message: { _ in
            Text("Smaže se i kamarádům při další synchronizaci.")
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Zatím žádné hry", systemImage: "chart.bar.xaxis")
        } description: {
            Text("Ve Hře v nastavení vyber, u kterého panelu sedíš a s jakým balíčkem hraješ. Na konci hry se výsledek zapíše sám.")
        } actions: {
            Button("Zapsat hru ručně") { sheet = .record }
                .buttonStyle(.gold)
        }
        .foregroundStyle(Color.kartickyLore)
    }

    // MARK: - Přehled

    private func overview(_ mine: PlayerStats) -> some View {
        // Při velkém písmu pod sebou, ať se popisky nelámou po slabikách.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(alignment: .leading, spacing: 10) {
            layout {
                StatTile(value: Text(verbatim: "\(mine.overall.games)"), label: Text("odehraných her"))
                StatTile(
                    value: Text(verbatim: percent(mine.overall.winRate)),
                    label: Text("výher (\(mine.overall.wins))"),
                    tint: mine.overall.performance >= 1 ? .kartickyPositive : .kartickyHeading
                )
                StatTile(value: Text(verbatim: percent(mine.overall.expectedRate)), label: Text("průměr u stolu"))
            }
            HStack(spacing: 10) {
                FormDots(form: mine.form)
                Spacer(minLength: 8)
                if let minutes = mine.averageMinutes {
                    Label("\(minutes) min na hru", systemImage: "clock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
    }

    private func insights(_ mine: PlayerStats) -> some View {
        let insights = mine.insights + mine.breakdownInsights(matches: stats.data.matches)
        return Group {
            if !insights.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Ornament("Rozbor")
                    ForEach(insights, id: \.self) { insight in
                        InsightRow(insight: insight)
                    }
                }
            }
        }
    }

    private func decks(_ mine: PlayerStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Balíčky")
            ForEach(mine.decks) { result in
                DeckResultRow(result: result)
            }
            if mine.decks.isEmpty {
                Text("Ve hrách zatím nemáš vybraný balíček.").font(.subheadline).foregroundStyle(Color.kartickyMuted)
            }
        }
    }

    private func opponents(_ mine: PlayerStats) -> some View {
        Group {
            if !mine.opponents.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Ornament("Soupeři")
                    ForEach(mine.opponents.prefix(8)) { opponent in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: opponent.name).font(.headline).foregroundStyle(Color.kartickyHeading)
                                if !opponent.decks.isEmpty {
                                    Text(verbatim: opponent.decks.prefix(3).joined(separator: ", "))
                                        .font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            Text("Ty \(opponent.myWins) : \(opponent.theirWins)")
                                .font(.cinzel(17, relativeTo: .headline))
                                .monospacedDigit()
                                .foregroundStyle(opponent.myWins >= opponent.theirWins ? Color.kartickyPositive : Color.kartickyWarning)
                            Text(verbatim: "· \(gamesCount(opponent.games))").font(.caption).foregroundStyle(Color.kartickyMuted)
                        }
                        .padding(12)
                        .gildedPanel(cornerRadius: 14)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    // MARK: - Parta

    private var party: some View {
        let keys = [stats.profile.playerKey] + stats.friends.map(\.profile.playerKey)
        let board = leaderboard(stats.data.matches, playerKeys: keys)
        return Group {
            if board.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Ornament("Parta")
                    ForEach(Array(board.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 12) {
                            Text(verbatim: "\(index + 1).")
                                .font(.cinzel(18, relativeTo: .headline))
                                .foregroundStyle(index == 0 ? Color.kartickyAccent : Color.kartickyMuted)
                                .frame(width: 30, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: row.playerKey == stats.profile.playerKey ? stats.myName : Friend.displayName(row.name))
                                    .font(.headline).foregroundStyle(Color.kartickyHeading)
                                if let deck = row.bestDeck {
                                    Text("Nejlíp: \(deck)").font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(verbatim: percent(row.record.winRate)).font(.cinzel(17, relativeTo: .headline)).monospacedDigit()
                                Text(verbatim: "\(row.record.wins) / \(gamesCount(row.record.games))")
                                    .font(.caption)
                                    .foregroundStyle(Color.kartickyMuted)
                            }
                        }
                        .padding(12)
                        .gildedPanel(cornerRadius: 14)
                        .accessibilityElement(children: .combine)
                    }
                    Text("Pořadí podle výher proti průměru u stolu: výhra ve čtyřech váží víc než ve dvou.")
                        .font(.footnote).foregroundStyle(Color.kartickyMuted)
                }
            } else if stats.friends.isEmpty {
                Button { sheet = .party } label: {
                    Label("Propojit se s kamarádem", systemImage: "person.2.wave.2")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.gold)
            }
        }
    }

    // MARK: - Hry

    private var history: some View {
        Group {
            if !stats.matches.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Ornament(verbatim: String(localized: "Odehrané hry · \(stats.matches.count)"))
                    ForEach(stats.matches.prefix(50)) { match in
                        let hasFilm = game?.filmIds.contains(match.id) == true
                        MatchRow(match: match, me: stats.profile.playerKey, playFilm: hasFilm ? { openFilm(match) } : nil)
                            .contextMenu {
                                Button("Smazat hru", systemImage: "trash", role: .destructive) { deleting = match }
                            }
                    }
                }
                .fullScreenCover(item: $film) { GameFilmScreen(film: $0.film) }
            }
        }
    }

    private func openFilm(_ match: MatchRecord) {
        Task { film = OpenFilm(await game?.gameLog(match.id)) }
    }
}

#if DEBUG
#Preview {
    NavigationStack { StatsScreen() }
        .environment(StatsModel.preview())
        .environment(AppModel.preview())
}
#endif
