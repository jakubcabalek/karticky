import Foundation
import Testing
@testable import KartickyCore

@Test func artBoxInsideCardIsDropped() {
    let card = PhotoRectangle(x: 0.1, y: 0.1, width: 0.4, height: 0.55)
    let art = PhotoRectangle(x: 0.14, y: 0.35, width: 0.32, height: 0.25)
    let other = PhotoRectangle(x: 0.55, y: 0.1, width: 0.4, height: 0.55)
    #expect(cardRectangles([art, card, other]) == [1, 2])
}

@Test func cardsReadRowByRow() {
    // Vision: y roste nahoru. Horní řádek (y 0.5) dřív než dolní (y 0.05), v řádku zleva.
    let topRight = PhotoRectangle(x: 0.5, y: 0.52, width: 0.3, height: 0.4)
    let topLeft = PhotoRectangle(x: 0.1, y: 0.5, width: 0.3, height: 0.4)
    let bottom = PhotoRectangle(x: 0.1, y: 0.05, width: 0.3, height: 0.4)
    #expect(cardRectangles([bottom, topRight, topLeft]) == [2, 1, 0])
    #expect(cardRectangles([]).isEmpty)
}

@Test func summaryInCzech() {
    #expect(photoScanSummary(photos: 1, added: 1, missed: 0) == "Z 1 fotky: 1 karta přidána")
    #expect(photoScanSummary(photos: 2, added: 3, missed: 1) == "Z 2 fotek: 3 karty přidány, 1 nepřečtená")
    #expect(photoScanSummary(photos: 5, added: 12, missed: 2) == "Z 5 fotek: 12 karet přidáno, 2 nepřečtené")
    #expect(photoScanSummary(photos: 1, added: 0, missed: 1) == "Z 1 fotky: žádná karta nepřidána, 1 nepřečtená")
}

@Test func realVisionResultForTwoCards() {
    // Skutečný výsledek VNDetectRectanglesRequest pro fotku dvou karet vedle sebe: kromě karet
    // našel i vnitřní rámeček, textové pole a ilustraci první karty.
    let boxes = [
        PhotoRectangle(x: 0.0689, y: 0.1308, width: 0.3727, height: 0.7115),
        PhotoRectangle(x: 0.5430, y: 0.1491, width: 0.3677, height: 0.7050),
        PhotoRectangle(x: 0.0830, y: 0.1584, width: 0.3413, height: 0.6623),
        PhotoRectangle(x: 0.0932, y: 0.2384, width: 0.3218, height: 0.5698),
        PhotoRectangle(x: 0.1081, y: 0.4449, width: 0.2861, height: 0.3063)
    ]
    #expect(cardRectangles(boxes) == [0, 1])
}
