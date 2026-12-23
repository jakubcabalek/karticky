import CoreImage
import Foundation
import KartickyCore

/// Skener z aplikace: `CardImageReader` a `LiveScanner`.
struct Pipeline {
    static let title = "nový"
    static func isGuess(_ result: ScanIdentification) -> Bool { result.editionGuessed }
    static let interval = 0.15
    private let index: ArtIndex?
    private var live = LiveScanner()
    private(set) var reading: ScanReading?
    private(set) var foundCard = false
    /// Co se přečetlo ze snímků téhle karty (`--lines`).
    private(set) var trace: [String] = []
    private let context = CIContext()

    init(index: Data?) { self.index = index.flatMap(ArtIndex.init) }

    mutating func start() {
        live = LiveScanner()
        reading = nil
        trace = []
    }

    /// Jeden snímek; `true`, když je karta přečtená.
    mutating func see(_ image: CIImage, now: Double) -> Bool {
        let frame: CameraFrame
        foundCard = false
        if let card = CardImageReader.findCard(in: image).flatMap({ CardImageReader.straighten(image, $0, context: context) }) {
            foundCard = true
            frame = CardImageReader.read(card, index: index, context: context)
        } else if let whole = context.createCGImage(image, from: image.extent) {
            let region = CGRect(x: 0.15, y: 0.2, width: 0.7, height: 0.6)
            frame = CameraFrame(lines: CardImageReader.readLines(whole, region: region), cardFound: false)
        } else { return false }
        let clues = scanClues(frame.lines)
        let line = clues.collectorLine.map { "\($0.set)/\($0.number) \($0.lang ?? "?")" } ?? "–"
        let art = frame.art.map { "\($0.id.prefix(8)) \($0.distance) \($0.confidence)" } ?? "–"
        trace.append(
            "karta \(frame.cardFound), ilustrace \(art), řádek edice \(line), číslo \(clues.number ?? "–"), rok \(clues.year.map(String.init) ?? "–")"
                + ": " + frame.lines.joined(separator: " | ")
        )
        let read = live.see(ScanSighting(lines: frame.lines, art: frame.art, cardInFrame: frame.cardFound), now: now)
        reading = read?.reading
        return read != nil
    }

    func identify(_ cards: Cards) async -> ScanIdentification {
        let lookup = ScanLookup(
            bySetNumber: { cards.bySetNumber($0, $1, $2) }, byName: { cards.byName($0, $1, $2) }, fuzzy: { _ in nil },
            printings: { cards.printings($0) }, byId: { cards.byId[$0] }
        )
        guard let reading else { return .notFound }
        return await identifyScan(reading, lookup: lookup)
    }
}
