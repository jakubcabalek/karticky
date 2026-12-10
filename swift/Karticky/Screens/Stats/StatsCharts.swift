import Charts
import KartickyCore
import KartickyUI
import SwiftUI

/// Vývoj úspěšnosti: klouzavé procento výher z posledních 10 her (zlatá čára) a průměr u stolu
/// za stejné hry (čárkovaně). Nad průměrem = daří se líp než náhodě.
struct WinTrendChart: View {
    let points: [TrendPoint]

    var body: some View {
        Chart {
            ForEach(points) { point in
                LineMark(x: .value("Hra", point.index), y: .value("Výhry", point.rollingRate), series: .value("Řada", "výhry"))
                    .foregroundStyle(Color.kartickyAccent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.monotone)
                LineMark(
                    x: .value("Hra", point.index), y: .value("Průměr", point.rollingExpected), series: .value("Řada", "průměr")
                )
                .foregroundStyle(Color.kartickyMuted)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }
            if let last = points.last {
                PointMark(x: .value("Hra", last.index), y: .value("Výhry", last.rollingRate))
                    .foregroundStyle(Color.kartickyAccent)
                    .annotation(position: .top, alignment: .trailing) {
                        Text(verbatim: percent(last.rollingRate))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.kartickyAccent)
                    }
            }
        }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(values: [0, 0.25, 0.5, 0.75, 1]) { value in
                AxisGridLine()
                AxisValueLabel { Text(verbatim: percent(value.as(Double.self) ?? 0)) }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartLegend(.hidden)
        .frame(height: 180)
        .accessibilityElement()
        .accessibilityLabel(Text("Vývoj výher"))
        .accessibilityValue(Text(verbatim: points.last.map { "Posledních 10 her \(percent($0.rollingRate))" } ?? ""))
    }
}

/// Procento výher po měsících (sloupce), nad sloupcem výhry z her.
struct MonthlyChart: View {
    let months: [MonthResult]

    var body: some View {
        Chart(months) { month in
            BarMark(x: .value("Měsíc", label(month.month)), y: .value("Výhry", month.record.winRate))
                .foregroundStyle(LinearGradient(
                    colors: [Color(hex: 0xC9923F), Color(hex: 0xF6DDA0)], startPoint: .bottom, endPoint: .top
                ))
                .cornerRadius(4)
                .annotation(position: .top) {
                    Text(verbatim: "\(month.record.wins)/\(month.record.games)")
                        .font(.caption2)
                        .foregroundStyle(Color.kartickyMuted)
                }
        }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(values: [0, 0.5, 1]) { value in
                AxisGridLine()
                AxisValueLabel { Text(verbatim: percent(value.as(Double.self) ?? 0)) }
            }
        }
        .frame(height: 150)
        .accessibilityElement(children: .combine)
    }

    /// „2026-11“ → „11/26“.
    private func label(_ month: String) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2 else { return month }
        return "\(Int(parts[1]) ?? 0)/\(parts[0].suffix(2))"
    }
}

/// Skupina (velitel, barva, stůl) jako řádek: barvy, název, pruh výher proti průměru, procento.
struct GroupResultRow: View {
    let group: GroupResult
    var showsColors = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Při velkém písmu tečky, název a procento pod sebou, ať se jméno velitele nezkracuje.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 6) {
            layout {
                if showsColors, !group.colors.isEmpty {
                    ManaDots(colors: ManaColor.from(group.colors), size: 11)
                }
                Text(verbatim: group.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(verbatim: percent(group.record.winRate))
                    .font(.cinzel(16, relativeTo: .headline))
                    .monospacedDigit()
                    .foregroundStyle(group.record.performance >= 1 ? Color.kartickyPositive : Color.kartickyHeading)
            }
            WinBar(record: group.record)
            Text(verbatim: "\(group.record.wins) výher · \(gamesCount(group.record.games)) · průměr \(percent(group.record.expectedRate))")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
        }
        .padding(12)
        .gildedPanel(cornerRadius: 14)
        .accessibilityElement(children: .combine)
    }
}

/// Barvy many vedle sebe: tečka barvy a procento výher pod ní.
struct ColorResultsStrip: View {
    let groups: [GroupResult]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Při velkém písmu se pět barev vedle sebe nevejde: dvě na řádek.
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: typeSize.isAccessibilitySize ? 2 : max(groups.count, 1))
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(groups) { group in
                VStack(spacing: 4) {
                    ManaDots(colors: ManaColor.from([group.key]), size: 22)
                    Text(verbatim: percent(group.record.winRate))
                        .font(.cinzel(15, relativeTo: .subheadline))
                        .monospacedDigit()
                        .foregroundStyle(group.record.performance >= 1 ? Color.kartickyPositive : Color.kartickyHeading)
                    Text(verbatim: gamesCount(group.record.games))
                        .font(.caption2)
                        .foregroundStyle(Color.kartickyMuted)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 12)
        .gildedPanel(cornerRadius: 14)
    }
}

/// Můj balíček proti soupeřovu: jeho balíček, kdo s ním hrál, skóre.
struct MatchupRow: View {
    let matchup: MatchupResult
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Při velkém písmu skóre pod jménem balíčku.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    ManaDots(colors: ManaColor.from(matchup.deck.colors), size: 10)
                    Text(verbatim: matchup.deck.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                }
                Text(verbatim: matchup.owner).font(.caption).foregroundStyle(Color.kartickyMuted)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "\(matchup.myWins) : \(matchup.theirWins)")
                    .font(.cinzel(16, relativeTo: .headline))
                    .monospacedDigit()
                    .foregroundStyle(matchup.myWins >= matchup.theirWins ? Color.kartickyPositive : Color.kartickyWarning)
                Text(verbatim: "· \(gamesCount(matchup.games))").font(.caption).foregroundStyle(Color.kartickyMuted)
            }
        }
        .padding(12)
        .gildedPanel(cornerRadius: 14)
        .accessibilityElement(children: .combine)
    }
}
