import Foundation

// Skenování z fotek: na jedné fotce může být víc kart (rozložený balíček). Vision najde obdélníky
// s poměrem karty, mezi nimi ale i okénko s ilustrací uvnitř karty; to se vyřadí. Souhrn po
// dočtení fotek česky.

/// Obdélník nalezený na fotce (souřadnice 0–1 jako ve Vision).
public struct PhotoRectangle: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var confidence: Double

    public init(x: Double, y: Double, width: Double, height: Double, confidence: Double = 1) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.confidence = confidence
    }

    public var area: Double { width * height }

    /// Kolik plochy tohohle obdélníku leží v `other` (0–1).
    public func overlap(in other: PhotoRectangle) -> Double {
        let left = max(x, other.x), right = min(x + width, other.x + other.width)
        let bottom = max(y, other.y), top = min(y + height, other.y + other.height)
        guard right > left, top > bottom, area > 0 else { return 0 }
        return (right - left) * (top - bottom) / area
    }
}

/// Indexy obdélníků, které jsou samostatné karty: obdélník ležící z většiny uvnitř většího
/// (ilustrace, textové pole) vypadne. Pořadí čtení: shora dolů, zleva doprava (po řádcích).
public func cardRectangles(_ rectangles: [PhotoRectangle]) -> [Int] {
    let kept = rectangles.indices.filter { index in
        let rectangle = rectangles[index]
        return !rectangles.indices.contains { other in
            other != index && rectangles[other].area > rectangle.area && rectangle.overlap(in: rectangles[other]) > 0.6
        }
    }
    // Řádky: karty, jejichž středy jsou svisle blíž než polovina výšky, jsou v jednom řádku.
    return kept.sorted { lhs, rhs in
        let first = rectangles[lhs], second = rectangles[rhs]
        let firstMid = first.y + first.height / 2, secondMid = second.y + second.height / 2
        if abs(firstMid - secondMid) > min(first.height, second.height) / 2 { return firstMid > secondMid }
        return first.x < second.x
    }
}

/// „Z 2 fotek: 7 karet přidáno, 1 nepřečtená“.
public func photoScanSummary(photos: Int, added: Int, missed: Int) -> String {
    var text = "Z \(photos) \(czechPlural(photos, "fotky", "fotek", "fotek")): "
    text += added == 0 ? "žádná karta nepřidána" : "\(cardsWord(added)) \(czechPlural(added, "přidána", "přidány", "přidáno"))"
    if missed > 0 { text += ", \(missed) \(czechPlural(missed, "nepřečtená", "nepřečtené", "nepřečtených"))" }
    return text
}
