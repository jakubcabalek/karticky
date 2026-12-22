import CoreImage
import Foundation
import KartickyCore
import Vision

/// Čtení fotky celého stolu pro „Spočítat boj“: najde karty (i malé a tapnuté), rozhodne stranu
/// a tapnutí (`tableSpots` v KartickyCore) a každou kartu srovná a přečte v obou natočeních
/// (soupeřovy karty leží vzhůru nohama). Srovnání a čtení textu sdílí se skenerem (`CardImageReader`).
/// Měří se nástrojem `tools/table-bench` na syntetických fotkách stolu.
enum TablePhotoReader {
    /// Karta z fotky stolu.
    struct Card: Sendable {
        var index: Int
        var seat: Int
        var tapped: Bool
        var lines: [String]
        var flipped: [String]
    }

    /// Přečtená fotka: karty, všechny obdélníky (pro hledání bytosti pod aurou) a poměr stran fotky.
    struct Result: Sendable {
        var cards: [Card]
        var rectangles: [PhotoRectangle]
        var aspect: Double
    }

    /// Nastavení hledání obdélníků (laděné nástrojem `tools/table-bench`).
    struct Settings: Sendable {
        var minimumSize: Float = 0.03
        var minimumConfidence: Float = 0.5
        var quadratureTolerance: Float = 30
        var maximumObservations = 60
    }

    static func read(_ data: Data, settings: Settings = Settings()) -> Result {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return Result(cards: [], rectangles: [], aspect: 1)
        }
        let context = CIContext()
        let observations = rectangles(in: image, settings: settings)
        let rectangles = observations.map { observation in
            PhotoRectangle(
                x: observation.boundingBox.minX, y: observation.boundingBox.minY,
                width: observation.boundingBox.width, height: observation.boundingBox.height,
                confidence: Double(observation.confidence)
            )
        }
        let aspect = image.extent.height > 0 ? image.extent.width / image.extent.height : 1
        let cards = tableSpots(rectangles, imageAspect: aspect).compactMap { spot -> Card? in
            guard let card = CardImageReader.straighten(image, observations[spot.index], context: context) else { return nil }
            let lines = CardImageReader.readLines(card, region: nil)
            let turned = CIImage(cgImage: card).oriented(.down)
            let flipped = context.createCGImage(turned, from: turned.extent).map { CardImageReader.readLines($0, region: nil) } ?? []
            return Card(index: spot.index, seat: spot.seat, tapped: spot.tapped, lines: lines, flipped: flipped)
        }
        return Result(cards: cards, rectangles: rectangles, aspect: aspect)
    }

    /// Obdélníky s poměrem karty, na výšku i na šířku (Vision bere poměr kratší ku delší straně).
    static func rectangles(in image: CIImage, settings: Settings) -> [VNRectangleObservation] {
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.6
        request.maximumAspectRatio = 0.85
        request.minimumSize = settings.minimumSize
        request.minimumConfidence = settings.minimumConfidence
        request.quadratureTolerance = settings.quadratureTolerance
        request.maximumObservations = settings.maximumObservations
        try? VNImageRequestHandler(ciImage: image, options: [:]).perform([request])
        return request.results ?? []
    }
}
