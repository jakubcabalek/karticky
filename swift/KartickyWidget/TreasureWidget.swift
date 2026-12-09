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
            TreasureWidgetFamilyView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { KartickyBackground() }
                .widgetURL(URL(string: "karticky://hodnota"))
        }
        .configurationDisplayName("Hodnota pokladu")
        .description("Kolik má tvoje sbírka, jak se změnila za týden a graf za 30 dní.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Velikost widgetu z prostředí WidgetKitu.
private struct TreasureWidgetFamilyView: View {
    let snapshot: TreasureSnapshot?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        TreasureWidgetView(snapshot: snapshot, family: family)
    }
}

@main
struct KartickyWidgets: WidgetBundle {
    var body: some Widget {
        TreasureWidget()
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
