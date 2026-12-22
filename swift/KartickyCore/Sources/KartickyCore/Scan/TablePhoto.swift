import Foundation

// Fotka stolu pro výpočet boje: karty leží ve dvou řadách (moje blíž k fotoaparátu, soupeřovy
// naproti), tapnuté jsou otočené na šířku. Z obdélníků, které najde Vision, tady poznáme, čí karta
// je a jestli je tapnutá; jména karet čte aplikace stejně jako u skenování z fotek.

/// Karta nalezená na fotce stolu.
public struct TableSpot: Hashable, Sendable {
    /// Index do pole obdélníků z Vision.
    public var index: Int
    /// 0 = moje strana (dolní část fotky), 1 = soupeř (horní část).
    public var seat: Int
    public var tapped: Bool
}

/// Karty na fotce stolu: bez vnořených obdélníků (ilustrace, textové pole), každá se stranou
/// a tapnutím. `imageAspect` = šířka / výška fotky v pixelech (souřadnice Vision jsou 0–1 v obou osách).
/// Pořadí: moje karty, pak soupeřovy, v každé řadě zleva doprava.
public func tableSpots(_ rectangles: [PhotoRectangle], imageAspect: Double) -> [TableSpot] {
    let kept = cardRectangles(rectangles)
    guard !kept.isEmpty else { return [] }
    func middle(_ index: Int) -> Double { rectangles[index].y + rectangles[index].height / 2 }
    func tapped(_ index: Int) -> Bool { rectangles[index].width * imageAspect > rectangles[index].height }
    // Kratší strana karty ve výškových jednotkách: měřítko pro „mezera mezi řadami“.
    func shortSide(_ index: Int) -> Double {
        min(rectangles[index].width * imageAspect, rectangles[index].height)
    }
    // Hranice mezi stranami: největší svislá mezera mezi středy karet, když je zřetelná;
    // jinak střed fotky.
    let middles = kept.map(middle).sorted()
    var boundary = 0.5
    if middles.count >= 2 {
        let sides = kept.map(shortSide).sorted()
        let typical = sides[sides.count / 2]
        let gaps = zip(middles, middles.dropFirst()).map { (gap: $1 - $0, at: ($0 + $1) / 2) }
        if let widest = gaps.max(by: { $0.gap < $1.gap }), widest.gap > typical * 0.75 {
            boundary = widest.at
        }
    }
    // Vision má počátek vlevo dole: menší y = blíž k fotografovi = moje strana.
    let spots = kept.map { TableSpot(index: $0, seat: middle($0) < boundary ? 0 : 1, tapped: tapped($0)) }
    return spots.sorted { lhs, rhs in
        lhs.seat != rhs.seat ? lhs.seat < rhs.seat : rectangles[lhs.index].x < rectangles[rhs.index].x
    }
}

/// Na čem nejspíš leží aura nebo vybavení: nejbližší bytost téže strany (podle středů obdélníků).
/// `creatures`: indexy obdélníků s bytostmi a jejich strana.
public func nearestHost(
    of attachment: Int, seat: Int, creatures: [(index: Int, seat: Int)], rectangles: [PhotoRectangle], imageAspect: Double
) -> Int? {
    func center(_ index: Int) -> (x: Double, y: Double) {
        let rectangle = rectangles[index]
        return ((rectangle.x + rectangle.width / 2) * imageAspect, rectangle.y + rectangle.height / 2)
    }
    let origin = center(attachment)
    return creatures.filter { $0.seat == seat && $0.index != attachment }.min { lhs, rhs in
        let left = center(lhs.index), right = center(rhs.index)
        return hypot(left.x - origin.x, left.y - origin.y) < hypot(right.x - origin.x, right.y - origin.y)
    }?.index
}

/// Patří karta do výpočtu boje? Čisté země ne (manlandy jako bytosti ano), všechno ostatní ano:
/// bytosti, aury, vybavení a anthemy mění boj.
public func matters(inCombat card: CardPrinting) -> Bool {
    let type = card.typeLine
    if type.contains("Creature") { return true }
    return !type.contains("Land")
}

/// „Na fotce 9 karet: 6 tvých, 3 soupeřovy, 1 nepřečtená“.
public func tablePhotoSummary(mine: Int, theirs: Int, missed: Int) -> String {
    let total = mine + theirs
    var text = total == 0 ? "Na fotce jsem žádnou kartu nepřečetl" : "Na fotce \(cardsWord(total)): \(mine) \(czechPlural(mine, "tvoje", "tvoje", "tvých")), \(theirs) \(czechPlural(theirs, "soupeřova", "soupeřovy", "soupeřových"))"
    if missed > 0 { text += ", \(missed) \(czechPlural(missed, "nepřečtená", "nepřečtené", "nepřečtených"))" }
    return text
}
