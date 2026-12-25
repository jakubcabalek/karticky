import Charts
import KartickyCore
import KartickyUI
import SwiftUI

// Panely detailu balíčku, které jen ukazují čísla: křivka many s legalitou, typy karet a odehrané hry.

struct DeckCurvePanel: View {
    let deck: Deck
    let stats: DeckStats

    var body: some View {
        let problems = deckProblems(deck)
        let labels = ["0", "1", "2", "3", "4", "5", "6", "7+"]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Křivka many")
                    .font(.cinzel(17, relativeTo: .headline))
                    .foregroundStyle(Color.kartickyHeading)
                Spacer()
                DeckLegalityLabel(format: deck.deckFormat, problems: problems)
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
}

private struct DeckLegalityLabel: View {
    let format: DeckFormat
    let problems: [String]

    var body: some View {
        if format == .casual {
            Text("Bez pravidel")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyMuted)
        } else if problems.isEmpty {
            Label { Text("Legální pro \(format.label)") } icon: { Image(systemName: "checkmark.seal.fill") }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyPositive)
        } else {
            Label { Text("\(problems.count)× nesedí pravidla") } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyWarning)
        }
    }
}

struct DeckTypesPanel: View {
    let stats: DeckStats

    var body: some View {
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

/// Jak se s balíčkem hraje (Statistiky): hry, výhry proti průměru u stolu, posledních 10 her.
struct DeckResultsPanel: View {
    let deck: Deck
    @Environment(StatsModel.self) private var matchStats
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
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
                .fixedSize(horizontal: false, vertical: true)
                WinBar(record: result.record)
                FormDots(form: result.form)
                DeckMatchHistory(
                    playerKey: matchStats.profile.playerKey, deckKey: result.deck.key, matches: matchStats.data.matches
                )
            }
        }
    }
}
