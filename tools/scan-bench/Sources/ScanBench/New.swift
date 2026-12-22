import CoreImage
import Foundation
import KartickyCore

/// Skener z aplikace: `CardImageReader` a `LiveScanner`.
struct Pipeline {
    static let title = "nový"
    static let interval = 0.15
    private let index: ArtIndex?
    private var live = LiveScanner()
    private(set) var reading: ScanReading?
    private(set) var foundCard = false
    private let context = CIContext()

    init(index: Data?) { self.index = index.flatMap(ArtIndex.init) }

    mutating func start() {
        live = LiveScanner()
        reading = nil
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
