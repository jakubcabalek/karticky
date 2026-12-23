import KartickyCore
import KartickyUI
import SwiftUI

// Řádky a drobné části obrazovky Statistiky.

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
    /// Hra má uložený průběh: tlačítko pustí její film.
    var playFilm: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            summary
            if let playFilm {
                Button(action: playFilm) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.kartickyAccent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Film hry")
            }
        }
        .padding(12)
        .gildedPanel(cornerRadius: 14)
    }

    private var summary: some View {
        let mine = match.seat(for: me)
        return HStack(alignment: .top, spacing: 12) {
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
        .accessibilityElement(children: .combine)
    }

    private var winnerLine: String {
        let winners = match.winners
        guard let winner = winners.first else { return String(localized: "Bez vítěze") }
        let deck = winner.deck.map { " · \($0.name)" } ?? ""
        return String(localized: "Vyhrál \(winner.name)\(deck)")
    }
}
