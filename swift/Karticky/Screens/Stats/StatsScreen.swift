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
                    .buttonStyle(GoldButtonStyle(cornerRadius: 22, horizontalPadding: 0))
                    .accessibilityLabel("Parta")
                }
                if mine.overall.games == 0 {
                    empty
                } else {
                    overview(mine)
                    insights(mine)
                    decks(mine)
                    opponents(mine)
                }
                party
                history
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        .navigationTitle("Statistiky")
        .navigationBarTitleDisplayMode(.inline)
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
        let insights = mine.insights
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
                                Text(verbatim: row.playerKey == stats.profile.playerKey ? stats.myName : row.name)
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
                        MatchRow(match: match, me: stats.profile.playerKey)
                            .contextMenu {
                                Button("Smazat hru", systemImage: "trash", role: .destructive) { deleting = match }
                            }
                    }
                }
            }
        }
    }
}

// MARK: - Části

/// Posledních až 10 her: zlatá = výhra, tmavá = prohra, nejnovější vlevo.
struct FormDots: View {
    let form: [Bool]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(form.enumerated()), id: \.offset) { _, won in
                Circle()
                    .fill(won ? Color.kartickyAccent : Color.kartickyMuted.opacity(0.35))
                    .frame(width: 12, height: 12)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Poslední hry: \(form.filter { $0 }.count) výher z \(form.count)"))
    }
}

struct InsightRow: View {
    let insight: Insight

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 20)
            Text(verbatim: insight.text)
                .font(.subheadline)
                .foregroundStyle(Color.kartickyHeading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gildedPanel(cornerRadius: 14)
    }

    private var symbol: String {
        switch insight.tone {
        case .good: "arrow.up.right.circle.fill"
        case .bad: "exclamationmark.triangle.fill"
        case .neutral: "lightbulb.fill"
        }
    }

    private var tint: Color {
        switch insight.tone {
        case .good: .kartickyPositive
        case .bad: .kartickyWarning
        case .neutral: .kartickyAccent
        }
    }
}

/// Balíček ve statistikách: barvy, jméno, velitel, procento výher s pruhem proti průměru, forma.
struct DeckResultRow: View {
    let result: DeckResult

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                ManaDots(colors: ManaColor.from(result.deck.colors), size: 12)
                Text(verbatim: result.deck.name)
                    .font(.cinzel(17, relativeTo: .headline))
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(verbatim: percent(result.record.winRate))
                    .font(.cinzel(17, relativeTo: .headline))
                    .monospacedDigit()
                    .foregroundStyle(result.record.performance >= 1 ? Color.kartickyPositive : Color.kartickyHeading)
            }
            WinBar(record: result.record)
            HStack {
                Text(verbatim: "\(result.record.wins) výher · \(gamesCount(result.record.games))")
                Spacer(minLength: 8)
                FormDots(form: result.form)
            }
            .font(.caption)
            .foregroundStyle(Color.kartickyMuted)
        }
        .padding(12)
        .gildedPanel(cornerRadius: 14)
        .accessibilityElement(children: .combine)
    }
}

/// Pruh výher se značkou průměru u stolu (kolik by vyhrával náhodný hráč).
struct WinBar: View {
    let record: WinRecord

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.kartickyMuted.opacity(0.2))
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0xC9923F), Color(hex: 0xF6DDA0)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, proxy.size.width * record.winRate))
                Rectangle()
                    .fill(Color.kartickyHeading.opacity(0.7))
                    .frame(width: 2, height: 12)
                    .offset(x: proxy.size.width * record.expectedRate - 1)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// Odehraná hra: datum, formát, kdo vyhrál a s čím, můj výsledek.
struct MatchRow: View {
    let match: MatchRecord
    let me: String

    var body: some View {
        let mine = match.seat(for: me)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: mine?.won == true ? "trophy.fill" : mine == nil ? "person.3" : "xmark.shield")
                .foregroundStyle(mine?.won == true ? Color.kartickyAccent : Color.kartickyMuted)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: winnerLine)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.kartickyHeading)
                Text(verbatim: match.seats.map { seat in seat.deck.map { "\(seat.name) (\($0.name))" } ?? seat.name }
                    .joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if let date = parseISODate(match.playedAt) {
                Text(date, format: .dateTime.day().month(.abbreviated))
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
            }
        }
        .padding(12)
        .gildedPanel(cornerRadius: 14)
        .accessibilityElement(children: .combine)
    }

    private var winnerLine: String {
        let winners = match.winners
        guard let winner = winners.first else { return String(localized: "Bez vítěze") }
        let deck = winner.deck.map { " · \($0.name)" } ?? ""
        return String(localized: "Vyhrál \(winner.name)\(deck)")
    }
}

#if DEBUG
#Preview {
    NavigationStack { StatsScreen() }
        .environment(StatsModel.preview())
        .environment(AppModel.preview())
}
#endif
