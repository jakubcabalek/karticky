import Foundation
import Testing
@testable import KartickyCore

// Živé skenování: kdy je karta přečtená, kdy se nesmí zapsat dvakrát a jak se pozná další karta.

private let line = ["Gray Merchant of Asphodel", "Creature — Zombie", "0075 C", "UNF • EN"]
private let name = ["Gray Merchant of Asphodel", "Creature — Zombie"]
private let typo = ["Gray Rnerchant of Asph0del"]

private func art(_ id: String, _ confidence: ArtMatch.Confidence = .high) -> ArtMatch { ArtMatch(id: id, confidence: confidence, distance: 60) }
private func shows(_ lines: [String], _ art: ArtMatch? = nil) -> ScanSighting { ScanSighting(lines: lines, art: art, cardInFrame: true) }
private let empty = ScanSighting(lines: [])

/// Pustí snímky po 0,1 s; vrátí přečtené karty a na kolikátém snímku byly.
private func run(_ scanner: inout LiveScanner, from start: TimeInterval = 0, _ sightings: [ScanSighting]) -> [(frame: Int, read: LiveRead)] {
    sightings.enumerated().compactMap { index, sighting in
        scanner.see(sighting, now: start + Double(index) / 10).map { (index + 1, $0) }
    }
}

@Test func agreeingCluesReadCardAtOnce() {
    var scanner = LiveScanner()
    let reads = run(&scanner, [shows(line, art("gm")), shows(line, art("gm"))])
    #expect(reads.map(\.frame) == [1])
    #expect(scanner.isLocked)
}

@Test func withoutArtworkRepeatedTextDecides() {
    var byLine = LiveScanner()
    #expect(run(&byLine, [shows(line), shows(line)]).map(\.frame) == [2])
    var byName = LiveScanner()
    #expect(run(&byName, [shows(name), shows(typo), shows(name), shows(name)]).map(\.frame) == [3])
    var once = LiveScanner()
    #expect(run(&once, [shows(name), empty, empty]).isEmpty)
}

@Test func modernCardWaitsForCollectorLineOldOneDoesNot() {
    // Ilustrace a jméno jsou jasné hned, číslo se přečte až ve druhém snímku: použije se.
    var modern = LiveScanner()
    let read = run(&modern, [shows(name, art("gm")), shows(line)])
    #expect(read.map(\.frame) == [2])
    #expect(read.first?.read.reading.clues.collectorLine?.number == "75")
    // Stará karta řádek edice nemá, rok na ní stačí.
    var old = LiveScanner()
    #expect(run(&old, [shows(["Blitzschlag", "Spontanzauber", "© 1995 Wizards of the Coast"], art("bolt"))]).count == 1)
}

@Test func cardLeftInFrameIsReadOnce() {
    // Gray Merchant (UNF 75) leží v rámečku 8 s a hýbe se: řádek, jméno, chyby OCR, odlesk, výpadky.
    var scanner = LiveScanner()
    var frames: [ScanSighting] = []
    for tick in 0..<80 {
        let frame: ScanSighting = switch tick % 8 {
        case 0, 1, 4: shows(line)
        case 2: shows(name, art("gm"))
        case 3: shows(typo)
        case 5: shows(["When this creature enters each"]) // místo jména řádek pravidel
        case 6: shows(["0076 C", "UNF • EN"]) // spletená číslice
        default: tick % 3 == 0 ? empty : shows([])
        }
        frames.append(frame)
    }
    frames += Array(repeating: empty, count: 12) + [shows(name), shows(line), shows(line)]
    #expect(run(&scanner, frames).count == 1)
    #expect(scanner.isLocked)
}

@Test func secondCopyAfterRemovalIsReadAgain() {
    var scanner = LiveScanner()
    #expect(run(&scanner, [shows(line), shows(line), shows(line)]).count == 1)
    #expect(run(&scanner, from: 0.3, Array(repeating: empty, count: 17)).isEmpty)
    #expect(!scanner.isLocked)
    let second = run(&scanner, from: 2.1, [shows(line), shows(line)])
    #expect(second.count == 1)
    #expect(second.first?.read.onTop == false)
}

@Test func otherCardOnTopIsReadWithoutEmptyFrame() {
    let bolt = ["Lightning Bolt", "Instant", "0146 C", "M10 • EN"]
    // Podle ilustrace a jména.
    var byArt = LiveScanner()
    _ = run(&byArt, [shows(line, art("gm"))])
    let reads = run(&byArt, from: 0.1, [shows([]), shows(["Lightning Bolt"], art("bolt")), shows(bolt, art("bolt")), shows(bolt, art("bolt"))])
    #expect(reads.map(\.frame) == [3])
    #expect(reads.first?.read.onTop == true)
    #expect(reads.first?.read.reading.names.first == "Lightning Bolt")
    // Bez indexu ilustrací podle čísla a jména.
    var byLine = LiveScanner()
    _ = run(&byLine, [shows(line), shows(line)])
    #expect(run(&byLine, from: 0.2, [shows(bolt), shows(bolt)]).map(\.frame) == [2])
}

@Test func otherNameAloneDoesNotReplaceLockedCard() {
    var scanner = LiveScanner()
    _ = run(&scanner, [shows(line), shows(line)])
    #expect(run(&scanner, from: 0.2, Array(repeating: shows(["Drain each opponent"]), count: 10)).isEmpty)
}

@Test func failedCardCanBeReadAgain() {
    var scanner = LiveScanner()
    #expect(run(&scanner, [shows(line), shows(line)]).count == 1)
    scanner.reset()
    #expect(run(&scanner, from: 0.2, [shows(line), shows(line)]).count == 1)
}

@Test func foundCardTeachesItsTranslatedName() {
    // Přečtené jen podle ilustrace: jméno se doplní z dohledané karty.
    var scanner = LiveScanner()
    _ = run(&scanner, Array(repeating: shows([], art("gm")), count: 3))
    #expect(scanner.isLocked)
    scanner.learn(CardPrinting(json: [
        "id": .string("x"), "name": .string("Gray Merchant of Asphodel"), "printedName": .string("Grauer Händler von Asphodel"),
        "set": .string("ths"), "collectorNumber": .string("89"),
    ]))
    let german = ["Grauer Händler von Asphodel", "0089 C", "THS • DE"]
    #expect(run(&scanner, from: 0.3, Array(repeating: shows(german), count: 5)).isEmpty)
}

@Test func readingJoinsCluesFromFrames() {
    let reading = ScanReading([
        shows(["Fulmine R"]), shows(["Fulmlne", "Istantaneo", "0123 R", "MH3 • IT"]), shows(["Fulmine", "0123 R", "MH3 ★ IT"]),
        shows(["0128 R", "MH3 • IT"]),
    ])
    #expect(reading.names.first == "Fulmine")
    #expect(reading.clues.collectorLine == CollectorLine(set: "mh3", number: "123", lang: "it"))
    #expect(reading.clues.foil == true)
    #expect(languagesFromTypeLine(reading.text).first == "it")
}
