import CoreImage
import Foundation
import KartickyCore
import Vision

/// Čtení fotky celého stolu pro „Spočítat boj“: najde karty (i malé a tapnuté), rozhodne stranu
/// a tapnutí (`tableSpots` v KartickyCore) a každou kartu srovná, zvětší a přečte v obou natočeních
/// (soupeřovy karty leží vzhůru nohama). Čtení textu sdílí se skenerem (`CardImageReader.readLines`).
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
        /// Výřezy fotky (sloupce × řádky), ve kterých se obdélníky hledají znovu: Vision fotku
        /// zmenšuje a malé karty na celé fotce stolu přehlédne. 0 = jen celá fotka.
        var tileColumns = 3
        var tileRows = 2
        /// Na kolik pixelů výšky se srovnaná karta zvětší před čtením textu.
        var readHeight: CGFloat = 1000
    }

    /// Čtyřúhelník karty v souřadnicích Vision celé fotky (0–1, počátek vlevo dole).
    struct Quad: Sendable {
        var topLeft: CGPoint
        var topRight: CGPoint
        var bottomLeft: CGPoint
        var bottomRight: CGPoint
        var confidence: Double

        var bounds: PhotoRectangle {
            let xs = [topLeft.x, topRight.x, bottomLeft.x, bottomRight.x]
            let ys = [topLeft.y, topRight.y, bottomLeft.y, bottomRight.y]
            return PhotoRectangle(
                x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!, confidence: confidence
            )
        }
    }

    static func read(_ data: Data, settings: Settings = Settings()) -> Result {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return Result(cards: [], rectangles: [], aspect: 1)
        }
        let context = CIContext()
        let found = quads(in: image, settings: settings)
        let distinct = distinctRectangles(found.map(\.bounds)).map { found[$0] }
        let rectangles = distinct.map(\.bounds)
        let aspect = image.extent.height > 0 ? image.extent.width / image.extent.height : 1
        let cards = tableSpots(rectangles, imageAspect: aspect).compactMap { spot -> Card? in
            guard let card = straighten(image, distinct[spot.index], height: settings.readHeight, context: context) else { return nil }
            let lines = CardImageReader.readLines(card, region: nil)
            let turned = CIImage(cgImage: card).oriented(.down)
            let flipped = context.createCGImage(turned, from: turned.extent).map { CardImageReader.readLines($0, region: nil) } ?? []
            return Card(index: spot.index, seat: spot.seat, tapped: spot.tapped, lines: lines, flipped: flipped)
        }
        return Result(cards: cards, rectangles: rectangles, aspect: aspect)
    }

    /// Obdélníky s poměrem karty na celé fotce i ve výřezech, přepočtené na souřadnice celé fotky.
    static func quads(in image: CIImage, settings: Settings) -> [Quad] {
        var result = detect(in: image, region: CGRect(x: 0, y: 0, width: 1, height: 1), settings: settings)
        guard settings.tileColumns > 0, settings.tileRows > 0 else { return result }
        // Výřezy se překrývají o čtvrtinu, ať karta na hranici leží celá aspoň v jednom.
        let width = 1 / (CGFloat(settings.tileColumns) * 0.75 + 0.25)
        let height = 1 / (CGFloat(settings.tileRows) * 0.75 + 0.25)
        var tileSettings = settings
        // Ve výřezu je karta relativně větší.
        tileSettings.minimumSize = min(0.9, settings.minimumSize / Float(min(width, height)))
        for column in 0..<settings.tileColumns {
            for row in 0..<settings.tileRows {
                let region = CGRect(x: CGFloat(column) * width * 0.75, y: CGFloat(row) * height * 0.75, width: width, height: height)
                result += detect(in: image, region: region, settings: tileSettings)
            }
        }
        return result
    }

    /// Obdélníky ve výřezu `region` (0–1 celé fotky), v souřadnicích celé fotky.
    private static func detect(in image: CIImage, region: CGRect, settings: Settings) -> [Quad] {
        let extent = image.extent
        let crop = CGRect(
            x: extent.minX + region.minX * extent.width, y: extent.minY + region.minY * extent.height,
            width: region.width * extent.width, height: region.height * extent.height
        )
        let part = image.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        let request = VNDetectRectanglesRequest()
        // Na šířku i na výšku: Vision bere poměr kratší ku delší straně.
        request.minimumAspectRatio = 0.6
        request.maximumAspectRatio = 0.85
        request.minimumSize = settings.minimumSize
        request.minimumConfidence = settings.minimumConfidence
        request.quadratureTolerance = settings.quadratureTolerance
        request.maximumObservations = settings.maximumObservations
        try? VNImageRequestHandler(ciImage: part, options: [:]).perform([request])
        func map(_ point: CGPoint) -> CGPoint {
            CGPoint(x: region.minX + point.x * region.width, y: region.minY + point.y * region.height)
        }
        return (request.results ?? []).map { observation in
            Quad(
                topLeft: map(observation.topLeft), topRight: map(observation.topRight),
                bottomLeft: map(observation.bottomLeft), bottomRight: map(observation.bottomRight),
                confidence: Double(observation.confidence)
            )
        }
    }

    /// Karta srovnaná podle rohů (na výšku) a zvětšená na `height` pixelů: malé karty z fotky
    /// stolu by jinak měly jméno na pár pixelů.
    static func straighten(_ image: CIImage, _ quad: Quad, height: CGFloat, context: CIContext) -> CGImage? {
        let size = image.extent.size
        let origin = image.extent.origin
        let corner = { (point: CGPoint) in
            CIVector(x: origin.x + point.x * size.width, y: origin.y + point.y * size.height)
        }
        var card = image.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": corner(quad.topLeft),
            "inputTopRight": corner(quad.topRight),
            "inputBottomLeft": corner(quad.bottomLeft),
            "inputBottomRight": corner(quad.bottomRight)
        ])
        if card.extent.width > card.extent.height { card = card.oriented(.right) }
        let scale = height / max(1, card.extent.height)
        if scale > 1 {
            card = card.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])
        }
        return context.createCGImage(card, from: card.extent.integral)
    }
}
