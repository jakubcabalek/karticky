import Charts
import KartickyCore
import KartickyUI
import SwiftUI
import WidgetKit

// MARK: - Data

struct TreasureEntry: TimelineEntry {
    var date: Date
    /// nil: aplikace ještě nic nezapsala.
    var snapshot: TreasureSnapshot?
}

struct TreasureProvider: TimelineProvider {
    func placeholder(in context: Context) -> TreasureEntry {
        TreasureEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (TreasureEntry) -> Void) {
        completion(TreasureEntry(date: Date(), snapshot: context.isPreview ? TreasureSnapshot.load() ?? .placeholder : .load()))
    }

    /// Data mění aplikace (a ta widget překreslí sama); jinak se jen podívá za 6 hodin.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TreasureEntry>) -> Void) {
        let now = Date()
        let entry = TreasureEntry(date: now, snapshot: .load())
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(6 * 3600))))
    }
}

// MARK: - Widget

struct TreasureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TreasureWidget", provider: TreasureProvider()) { entry in
            TreasureWidgetView(entry: entry)
                .containerBackground(for: .widget) { KartickyBackground() }
                .widgetURL(URL(string: "karticky://hodnota"))
        }
        .configurationDisplayName("Hodnota pokladu")
        .description("Kolik má tvoje sbírka, jak se změnila za týden a graf za 30 dní.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct KartickyWidgets: WidgetBundle {
    var body: some Widget {
        TreasureWidget()
    }
}

// MARK: - Vzhled

struct TreasureWidgetView: View {
    let entry: TreasureEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot {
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
            .font(.cinzel(11, relativeTo: .caption2))
            .foregroundStyle(Color.kartickyAccent)
            .lineLimit(1)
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

#Preview("Malý", as: .systemSmall) {
    TreasureWidget()
} timeline: {
    TreasureEntry(date: .now, snapshot: .placeholder)
    TreasureEntry(date: .now, snapshot: nil)
}

#Preview("Střední", as: .systemMedium) {
    TreasureWidget()
} timeline: {
    TreasureEntry(date: .now, snapshot: .placeholder)
}
