import Testing
@testable import KartickyCore

// Fotka 4:3 na šířku (aspect 4/3): karta na výšku má v souřadnicích Vision šířku 0,72 × výška / aspect.
private let aspect = 4.0 / 3.0

private func upright(_ x: Double, _ y: Double, height: Double = 0.2) -> PhotoRectangle {
    PhotoRectangle(x: x, y: y, width: 0.72 * height / aspect, height: height)
}

private func sideways(_ x: Double, _ y: Double, height: Double = 0.2) -> PhotoRectangle {
    // Tapnutá: na šířku, výška je kratší strana karty.
    let short = 0.72 * height
    return PhotoRectangle(x: x, y: y, width: height / aspect, height: short)
}

@Test func tableSpotsSplitRowsAndTapped() {
    let rectangles = [
        upright(0.1, 0.65), sideways(0.4, 0.68), // soupeř nahoře
        upright(0.1, 0.1), upright(0.35, 0.12), sideways(0.6, 0.12), // já dole
    ]
    let spots = tableSpots(rectangles, imageAspect: aspect)
    #expect(spots.map(\.index) == [2, 3, 4, 0, 1])
    #expect(spots.map(\.seat) == [0, 0, 0, 1, 1])
    #expect(spots.map(\.tapped) == [false, false, true, false, true])
}

@Test func tableSpotsDropArtBoxInsideCard() {
    let card = upright(0.1, 0.1)
    // Okénko ilustrace uvnitř karty je na šířku: nesmí se počítat jako tapnutá karta.
    let art = PhotoRectangle(x: card.x + 0.01, y: card.y + 0.1, width: card.width - 0.02, height: 0.06)
    let spots = tableSpots([card, art], imageAspect: aspect)
    #expect(spots.count == 1)
    #expect(spots.first?.tapped == false)
}

@Test func tableSpotsSingleRowUsesMiddle() {
    let spots = tableSpots([upright(0.1, 0.1), upright(0.4, 0.12)], imageAspect: aspect)
    #expect(spots.map(\.seat) == [0, 0])
}

@Test func nearestHostPicksClosestCreatureOnSameSide() {
    let rectangles = [upright(0.1, 0.1), upright(0.4, 0.1), upright(0.45, 0.12), upright(0.42, 0.7)]
    let host = nearestHost(of: 2, seat: 0, creatures: [(0, 0), (1, 0), (3, 1)], rectangles: rectangles, imageAspect: aspect)
    #expect(host == 1)
}

@Test func combatSkipsPlainLands() {
    func card(_ type: String) -> CardPrinting {
        CardPrinting(json: ["id": .string(type), "name": .string(type), "typeLine": .string(type)])
    }
    #expect(!matters(inCombat: card("Basic Land — Forest")))
    #expect(matters(inCombat: card("Land Creature — Forest Dryad")))
    #expect(matters(inCombat: card("Enchantment — Aura")))
    #expect(tablePhotoSummary(mine: 2, theirs: 3, missed: 1) == "Na fotce 5 karet: 2 tvoje, 3 soupeřovy, 1 nepřečtená")
}

@Test func tableSpotsIgnoreHugeRectangleAroundCards() {
    // Okraj podložky jako obrovský obdélník nesmí schovat karty uvnitř.
    let mat = PhotoRectangle(x: 0.02, y: 0.02, width: 0.96, height: 0.96)
    let spots = tableSpots([mat, upright(0.1, 0.1), upright(0.4, 0.12), upright(0.2, 0.7)], imageAspect: aspect)
    #expect(spots.map(\.index) == [1, 2, 3])
}

@Test func tableSpotsBoundaryStaysInMiddle() {
    // Dvě řady na mé straně (bytosti a pod nimi země) a soupeř nahoře: hranice je mezi hráči.
    let rectangles = [upright(0.1, 0.0), upright(0.4, 0.0), upright(0.1, 0.3), upright(0.4, 0.3), upright(0.2, 0.75)]
    let spots = tableSpots(rectangles, imageAspect: aspect)
    #expect(spots.filter { $0.seat == 0 }.count == 4)
}

@Test func distinctRectanglesMergeDuplicatesFromTiles() {
    let card = upright(0.1, 0.1)
    var shifted = card
    shifted.x += 0.003
    shifted.confidence = 0.9
    let other = upright(0.5, 0.1)
    #expect(distinctRectangles([card, shifted, other]) == [0, 2])
}

@Test func tableSpotsArtBoxAloneIsUntappedCard() {
    // Vision našel u jedné karty jen ilustraci (na šířku, menší než karta): netapnutá karta.
    let art = PhotoRectangle(x: 0.6, y: 0.15, width: 0.12 / aspect, height: 0.088)
    let rectangles = [upright(0.1, 0.1), upright(0.3, 0.12), sideways(0.45, 0.12), art, upright(0.2, 0.7)]
    let parts = cardParts(rectangles, imageAspect: aspect)
    #expect(parts.partial == [3])
    let spot = tableSpots(rectangles, imageAspect: aspect).first { $0.index == 3 }
    #expect(spot?.tapped == false)
    #expect(tableSpots(rectangles, imageAspect: aspect).first { $0.index == 2 }?.tapped == true)
}

@Test func tableSpotsDropFragments() {
    let crumb = PhotoRectangle(x: 0.8, y: 0.1, width: 0.02, height: 0.03)
    let spots = tableSpots([upright(0.1, 0.1), upright(0.4, 0.1), crumb], imageAspect: aspect)
    #expect(spots.map(\.index) == [0, 1])
}

@Test func cardFooterIsNotTuckedCard() {
    #expect(looksLikeCardFooter(["MOD • EN ANNA STEINBAUER"]))
    #expect(looksLikeCardFooter(["0123/0280 R"]))
    #expect(looksLikeCardFooter(["™ & © 2025 Wizards of the Coast"]))
    #expect(!looksLikeCardFooter(["Swiftfoot Boots", "Artifact — Equipment"]))
    #expect(!looksLikeCardFooter(["Rancor"]))
}
