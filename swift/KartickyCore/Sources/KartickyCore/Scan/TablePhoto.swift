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
    let sizedParts = cardParts(sized.map { rectangles[$0] }, imageAspect: imageAspect)
    let parts = TableCardParts(
        typicalLong: sizedParts.typicalLong,
        partial: Set(sizedParts.partial.map { sized[$0] }), fragments: Set(sizedParts.fragments.map { sized[$0] })
    )
    let whole = sized.filter { !parts.fragments.contains($0) }
    let kept = cardRectangles(whole.map { rectangles[$0] }).map { whole[$0] }
    guard !kept.isEmpty else { return [] }
    func middle(_ index: Int) -> Double { rectangles[index].y + rectangles[index].height / 2 }
    func tapped(_ index: Int) -> Bool {
        let landscape = rectangles[index].width * imageAspect > rectangles[index].height
        // Jen kus karty (ilustrace, textové pole) je natočený napříč kartou: ilustrace netapnuté karty
        // je na šířku, tapnuté na výšku.
        return parts.partial.contains(index) ? !landscape : landscape
    }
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

/// Velikost karty na fotce a obdélníky, které nejsou celá karta. Delší strana karty (v pixelových
/// poměrech) se bere ze čtvrtiny největších obdélníků; obdélník s delší stranou pod 72 % je jen kus
/// karty (ilustrace nebo textové pole, Vision obrys celé karty přehlédl), pod 45 % drobek.
public struct TableCardParts: Sendable, Hashable {
    public var typicalLong: Double
    public var partial: Set<Int>
    public var fragments: Set<Int>
}

public func cardParts(_ rectangles: [PhotoRectangle], imageAspect: Double) -> TableCardParts {
    func long(_ rectangle: PhotoRectangle) -> Double { max(rectangle.width * imageAspect, rectangle.height) }
    let longs = rectangles.map(long).sorted()
    guard !longs.isEmpty else { return TableCardParts(typicalLong: 0, partial: [], fragments: []) }
    let typical = longs[min(longs.count - 1, longs.count * 3 / 4)]
    var partial = Set<Int>(), fragments = Set<Int>()
    for (index, rectangle) in rectangles.enumerated() {
        let ratio = long(rectangle) / typical
        if ratio < 0.45 { fragments.insert(index) } else if ratio < 0.72 { partial.insert(index) }
    }
    return TableCardParts(typicalLong: typical, partial: partial, fragments: fragments)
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

/// Text vypadá jako spodní řádek karty (edice • jazyk, číslo karty, ilustrátor, copyright),
/// ne jako jméno zastrčené aury nebo vybavení.
public func looksLikeCardFooter(_ lines: [String]) -> Bool {
    lines.contains { line in
        let text = line.trimmingCharacters(in: .whitespaces)
        if text.contains("©") || text.contains("™") || text.range(of: "wizards", options: .caseInsensitive) != nil {
            return true
        }
        if text.range(of: #"\b\d{1,4}\s*/\s*\d{1,4}\b"#, options: .regularExpression) != nil { return true }
        if text.range(of: #"^(illus\.?|illustrated)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return text.range(of: #"\b[A-Z0-9]{3,5}\s*[•·*]\s*[A-Z]{2}\b"#, options: .regularExpression) != nil
    }
}
