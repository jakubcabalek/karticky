import Foundation
import KartickyCore
import KartickyUI
import WidgetKit

/// Zapisuje data pro widget „Hodnota pokladu“ (TreasureSnapshot) a dá widgetu vědět,
/// ať se překreslí. Bez App Group (třeba v testech) nedělá nic.
@MainActor
enum TreasureWidgetWriter {
    static func update(collection: [CardEntry], tracker: PriceTracker, display: PriceDisplay) {
        let snapshot = treasureSnapshot(collection: collection, tracker: tracker, display: display, now: Date())
        if snapshot.save() { WidgetCenter.shared.reloadAllTimelines() }
    }
}

/// Hodnota sbírky, změna za týden a 30 dní grafu v měně podle Nastavení.
@MainActor
func treasureSnapshot(collection: [CardEntry], tracker: PriceTracker, display: PriceDisplay, now: Date) -> TreasureSnapshot {
    let value = listValue(collection, display.currency)
    let change = tracker.weeklyChange(collection, currency: display.currency)
    let points = tracker.points(days: 30, currency: display.currency).map { display.amount($0.total) }
    let direction = change.map { changeDirection($0.change) } ?? 0
    return TreasureSnapshot(
        value: display.format(value.total), change: change.map { display.formatChange($0.change) }, direction: direction,
        period: change.map { periodText(days: $0.days) }, points: points, cards: totalCards(collection), updatedAt: now
    )
}

/// Kam se hodnota pohnula: 1 nahoru, -1 dolů, 0 drží se (pohyb pod půl centu se nepočítá).
/// Podle toho má změna barvu ve Sbírce, v Hodnotě pokladu i ve widgetu.
func changeDirection(_ change: Double) -> Int {
    change >= 0.005 ? 1 : change <= -0.005 ? -1 : 0
}

/// „za týden“, „za den“, „za 3 dny“, „za 5 dní“.
func periodText(days: Int) -> String {
    switch days {
    case 7: String(localized: "za týden")
    case 1: String(localized: "za den")
    case 2...4: String(localized: "za \(days) dny")
    default: String(localized: "za \(days) dní")
    }
}
