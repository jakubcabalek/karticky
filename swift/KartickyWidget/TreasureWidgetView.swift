import Charts
import KartickyCore
import KartickyUI
import SwiftUI
import WidgetKit

// Widget „Hodnota pokladu“: jen vzhled (soubor je i v KartickyTests kvůli snímkům).

// MARK: - Vzhled

/// Vzhled widgetu; velikost dostává zvenku, ať jde vyfotit ve snímkových testech aplikace.
struct TreasureWidgetView: View {
    let snapshot: TreasureSnapshot?
    let family: WidgetFamily

    var body: some View {
        content
            // Widget má pevnou plochu: při největším písmu by se název i částka zkrátily na „Hodno…“.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    @ViewBuilder private var content: some View {
        if let snapshot {
            switch family {
            case .systemMedium: medium(snapshot)
            default: small(snapshot)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                title
                Spacer(minLength: 0)
                Text("Otevři Kartičky, ať spočítám hodnotu sbírky.")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var title: some View {
        Text("Hodnota pokladu")
            .font(.caption2.weight(.bold))
            .textCase(.uppercase)
            .foregroundStyle(Color.kartickyMuted)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private func small(_ snapshot: TreasureSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            title
            value(snapshot, size: 22)
            change(snapshot)
            Spacer(minLength: 2)
            if snapshot.points.count >= 2 {
                Sparkline(points: snapshot.points).frame(maxHeight: 40)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ snapshot: TreasureSnapshot) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                title
                value(snapshot, size: 26)
                change(snapshot)
                Spacer(minLength: 0)
                Text(verbatim: cardCount(snapshot.cards))
                    .font(.caption2)
                    .foregroundStyle(Color.kartickyMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if snapshot.points.count >= 2 {
                Sparkline(points: snapshot.points)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func value(_ snapshot: TreasureSnapshot, size: CGFloat) -> some View {
        Text(verbatim: snapshot.value)
            .font(.cinzel(size, relativeTo: .title))
            .monospacedDigit()
            .foregroundStyle(Color.kartickyHeading)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
    }

    @ViewBuilder private func change(_ snapshot: TreasureSnapshot) -> some View {
        if let change = snapshot.change {
            HStack(spacing: 4) {
                Text(verbatim: change)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(changeColor(snapshot.direction))
                if let period = snapshot.period {
                    Text(verbatim: period).font(.caption2).foregroundStyle(Color.kartickyMuted)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    private func changeColor(_ direction: Int) -> Color {
        if direction > 0 { return .kartickyPositive }
        if direction < 0 { return .kartickyWarning }
        return .kartickyMuted
    }

    private func cardCount(_ count: Int) -> String {
        switch count {
        case 1: String(localized: "1 karta")
        case 2...4: String(localized: "\(count) karty")
        default: String(localized: "\(count) karet")
        }
    }
}

/// Zlatá čára s jemnou plochou, bez os (jako v kartě Hodnota pokladu).
private struct Sparkline: View {
    let points: [Double]

    var body: some View {
        let low = points.min() ?? 0
        let high = points.max() ?? 1
        let padding = max((high - low) * 0.15, 0.01)
        Chart(Array(points.enumerated()), id: \.offset) { index, value in
            AreaMark(x: .value("Den", index), yStart: .value("Min", low - padding), yEnd: .value("Hodnota", value))
                .foregroundStyle(Color.kartickyAccent.opacity(0.14))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Den", index), y: .value("Hodnota", value))
                .foregroundStyle(Color.kartickyAccent)
                .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (low - padding)...(high + padding))
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }
}
