import CoreImage
import Foundation
import ImageIO
import KartickyCore
import Vision

/// Čtení karty z obrázku přes Vision: srovnání obdélníku karty a text po řádcích. Používá ho živá
/// kamera (`CardCamera`) i skenování z fotek (víc karet na jedné fotce).
enum CardImageReader {
    /// Karta srovnaná podle čtyř rohů z Vision (na výšku).
    static func straighten(_ image: CIImage, _ card: VNRectangleObservation, context: CIContext) -> CGImage? {
        let size = image.extent.size
        let origin = image.extent.origin
        let corner = { (point: CGPoint) in
            CIVector(x: origin.x + point.x * size.width, y: origin.y + point.y * size.height)
        }
        var straightened = image.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": corner(card.topLeft),
            "inputTopRight": corner(card.topRight),
            "inputBottomLeft": corner(card.bottomLeft),
            "inputBottomRight": corner(card.bottomRight)
        ])
        if straightened.extent.width > straightened.extent.height { straightened = straightened.oriented(.right) }
        return context.createCGImage(straightened, from: straightened.extent)
    }

    /// Text karty po řádcích shora dolů. Bez opravy slov: jména karet nejsou ve slovníku.
    static func readLines(_ image: CGImage, region: CGRect?) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["it-IT", "de-DE", "fr-FR", "es-ES", "pt-BR", "en-US"]
        request.minimumTextHeight = 0.015
        if let region { request.regionOfInterest = region }
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let observations = (request.results ?? []).filter { ($0.topCandidates(1).first?.confidence ?? 0) > 0.3 }
        // Vision má počátek vlevo dole: shora dolů = od největšího y.
        return observations
            .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            .compactMap { $0.topCandidates(1).first?.string }
    }

    /// Karta z fotky stolu: strana, tapnutí a text v obou natočeních (soupeřovy karty bývají
    /// vzhůru nohama, tapnuté se srovnají na výšku jedním nebo druhým směrem).
    struct TableCard: Sendable {
        var index: Int
        var seat: Int
        var tapped: Bool
        var lines: [String]
        var flipped: [String]
    }

    /// Fotka stolu: přečtené karty, všechny obdélníky (pro hledání bytosti pod aurou) a poměr stran fotky.
    struct TablePhotoRead: Sendable {
        var cards: [TableCard]
        var rectangles: [PhotoRectangle]
        var aspect: Double
    }

    /// Karty na fotce stolu i s obdélníky (pro hledání bytosti pod aurou) a poměrem stran fotky.
    static func table(inPhoto data: Data) -> TablePhotoRead {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return TablePhotoRead(cards: [], rectangles: [], aspect: 1)
        }
        let context = CIContext()
        let request = VNDetectRectanglesRequest()
        // Na šířku i na výšku: Vision bere poměr kratší ku delší straně.
        request.minimumAspectRatio = 0.6
        request.maximumAspectRatio = 0.85
        // Celý stůl na jedné fotce: karty jsou malé.
        request.minimumSize = 0.03
        request.minimumConfidence = 0.5
        request.quadratureTolerance = 30
        request.maximumObservations = 60
        try? VNImageRequestHandler(ciImage: image, options: [:]).perform([request])
        let observations = request.results ?? []
        let rectangles = observations.map { observation in
            PhotoRectangle(
                x: observation.boundingBox.minX, y: observation.boundingBox.minY,
                width: observation.boundingBox.width, height: observation.boundingBox.height,
                confidence: Double(observation.confidence)
            )
        }
        let aspect = image.extent.height > 0 ? image.extent.width / image.extent.height : 1
        let cards = tableSpots(rectangles, imageAspect: aspect).compactMap { spot -> TableCard? in
            guard let card = straighten(image, observations[spot.index], context: context) else { return nil }
            let lines = readLines(card, region: nil)
            let turned = CIImage(cgImage: card).oriented(.down)
            let flipped = context.createCGImage(turned, from: turned.extent).map { readLines($0, region: nil) } ?? []
            return TableCard(index: spot.index, seat: spot.seat, tapped: spot.tapped, lines: lines, flipped: flipped)
        }
        return TablePhotoRead(cards: cards, rectangles: rectangles, aspect: aspect)
    }

    /// Všechny karty na fotce (rozložené vedle sebe): každá srovnaná a přečtená zvlášť, po řádcích
    /// shora dolů. Když se žádná karta jako obdélník nenajde, přečte se celá fotka jako jedna karta.
    static func cards(inPhoto data: Data) -> [CameraFrame] {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return [] }
        let context = CIContext()
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.6 // karta 63 × 88 mm ≈ 0,72
        request.maximumAspectRatio = 0.85
        request.minimumSize = 0.08
        request.minimumConfidence = 0.6
        request.quadratureTolerance = 25
        request.maximumObservations = 30
        try? VNImageRequestHandler(ciImage: image, options: [:]).perform([request])
        let observations = request.results ?? []
        let boxes = observations.map { observation in
            PhotoRectangle(
                x: observation.boundingBox.minX, y: observation.boundingBox.minY,
                width: observation.boundingBox.width, height: observation.boundingBox.height,
                confidence: Double(observation.confidence)
            )
        }
        let frames = cardRectangles(boxes).compactMap { index -> CameraFrame? in
            guard let card = straighten(image, observations[index], context: context) else { return nil }
            let lines = readLines(card, region: nil)
            return lines.isEmpty ? nil : CameraFrame(lines: lines, cardFound: true)
        }
        if !frames.isEmpty { return frames }
        guard let whole = context.createCGImage(image, from: image.extent) else { return [] }
        let lines = readLines(whole, region: nil)
        return lines.isEmpty ? [] : [CameraFrame(lines: lines, cardFound: false)]
    }
}
