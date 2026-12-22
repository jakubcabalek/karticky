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
    // Obdélníky mnohem větší než běžná karta (okraj podložky, stůl) by schovaly karty uvnitř.
    let areas = rectangles.map(\.area).sorted()
    let typicalArea = areas.isEmpty ? 0 : areas[areas.count / 2]
    let sized = rectangles.indices.filter { rectangles[$0].area <= max(typicalArea * 6, 0.08) }
    let kept = cardRectangles(sized.map { rectangles[$0] }).map { sized[$0] }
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
        // Hranice jen ve střední části fotky: u stolu bývá víc řad (bytosti, země) na každé straně
        // a mezi hráči je mezera největší.
        var gaps: [(gap: Double, at: Double)] = []
        for (lower, upper) in zip(middles, middles.dropFirst()) {
            let at = (lower + upper) / 2
            if at > 0.25 && at < 0.75 { gaps.append((upper - lower, at)) }
        }
        if let widest = gaps.max(by: { $0.gap < $1.gap }), widest.gap > typical * 1.2 {
            boundary = widest.at
        }
    }
    // Vision má počátek vlevo dole: menší y = blíž k fotografovi = moje strana.
    let spots = kept.map { TableSpot(index: $0, seat: middle($0) < boundary ? 0 : 1, tapped: tapped($0)) }
    return spots.sorted { lhs, rhs in
        lhs.seat != rhs.seat ? lhs.seat < rhs.seat : rectangles[lhs.index].x < rectangles[rhs.index].x
    }
}

/// Obdélníky nalezené vícekrát (celá fotka i výřezy): ze skoro stejných (překryv ≥ 70 % plochy
/// menšího a podobná velikost) zůstane ten s nejvyšší jistotou. Vrací indexy, které zůstanou.
public func distinctRectangles(_ rectangles: [PhotoRectangle]) -> [Int] {
    let order = rectangles.indices.sorted { rectangles[$0].confidence > rectangles[$1].confidence }
    var kept: [Int] = []
    for index in order {
        let rectangle = rectangles[index]
        let duplicate = kept.contains { other in
            let ratio = min(rectangle.area, rectangles[other].area) / max(rectangle.area, rectangles[other].area)
            let smaller = rectangle.area <= rectangles[other].area ? rectangle : rectangles[other]
            let larger = rectangle.area <= rectangles[other].area ? rectangles[other] : rectangle
            return ratio > 0.6 && smaller.overlap(in: larger) > 0.7
        }
        if !duplicate { kept.append(index) }
    }
    return kept.sorted()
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
