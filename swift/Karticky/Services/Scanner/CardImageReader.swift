import CoreImage
import Foundation
import ImageIO
import KartickyCore
import Vision

/// Co se přečetlo z jednoho obrázku karty: text shora dolů a ilustrace. Prázdné = karta v záběru není.
struct CameraFrame: Sendable {
    var lines: [String]
    /// Karta byla nalezena jako obdélník (jinak se četl střed záběru).
    var cardFound: Bool
    var art: ArtMatch?
}

/// Čtení karty z obrázku přes Vision: nalezení a srovnání karty, text a ilustrace. Používá ho živá
/// kamera (`CardCamera`) i skenování z fotek (víc karet na jedné fotce).
enum CardImageReader {
    /// Karta v záběru kamery. Vision s největším obdélníkem s poměrem karty (menší bývá ilustrace nebo
    /// textové pole uvnitř); černý okraj na tmavém stole nemá hranu, tam pomůže hledání dokumentu.
    static func findCard(in image: CIImage) -> VNRectangleObservation? {
        // Na hledání stačí zmenšený obrázek; rohy jsou ve zlomcích, takže platí i pro původní.
        let scale = min(1, 1280 / max(image.extent.width, image.extent.height))
        let handler = VNImageRequestHandler(ciImage: image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)), options: [:])
        let rectangles = VNDetectRectanglesRequest()
        rectangles.minimumAspectRatio = 0.6 // karta 63 × 88 mm ≈ 0,72
        rectangles.maximumAspectRatio = 0.85
        rectangles.minimumSize = 0.3
        rectangles.minimumConfidence = 0.6
        rectangles.quadratureTolerance = 25
        rectangles.maximumObservations = 8
        try? handler.perform([rectangles])
        let size = image.extent.size
        let area = { (box: CGRect) in box.width * box.height }
        // Ilustrace má poměr stran skoro jako karta, ale leží na šířku a je menší než půl karty.
        if let largest = rectangles.results?.max(by: { area($0.boundingBox) < area($1.boundingBox) }), isUpright(largest, size) {
            return largest
        }
        let document = VNDetectDocumentSegmentationRequest()
        try? handler.perform([document])
        return document.results?.first { $0.confidence > 0.6 && isUpright($0, size) && isCardShaped($0, size) }
    }

    private static func sides(_ card: VNRectangleObservation, _ size: CGSize) -> (width: CGFloat, height: CGFloat) {
        func length(_ from: CGPoint, _ to: CGPoint) -> CGFloat {
            hypot((from.x - to.x) * size.width, (from.y - to.y) * size.height)
        }
        return (
            (length(card.topLeft, card.topRight) + length(card.bottomLeft, card.bottomRight)) / 2,
            (length(card.topLeft, card.bottomLeft) + length(card.topRight, card.bottomRight)) / 2
        )
    }

    private static func isUpright(_ card: VNRectangleObservation, _ size: CGSize) -> Bool {
        let sides = sides(card, size)
        return sides.height > sides.width
    }

    private static func isCardShaped(_ card: VNRectangleObservation, _ size: CGSize) -> Bool {
        let sides = sides(card, size)
        return (0.62...0.82).contains(sides.width / max(1, sides.height)) && sides.height > size.height * 0.25
    }

    /// Srovnaná karta: ilustrace z indexu a text ze tří pruhů, kde je to, co kartu určuje (jméno, typ,
    /// řádek s číslem dole). Text pravidel se nečte. Kartu vzhůru nohama pozná ilustrace a otočí se.
    static func read(_ card: CGImage, index: ArtIndex?, context: CIContext) -> CameraFrame {
        let art = index.flatMap { index in pixels(card).flatMap(index.match) }
        var upright = card
        if let art, art.upsideDown {
            let turned = CIImage(cgImage: card).oriented(.down)
            upright = context.createCGImage(turned, from: turned.extent) ?? card
        }
        var lines = readStrips(upright, context: context)
        // Jméno nahoře není (neobvyklý rámeček, okraj obalu): přečte se celá karta.
        if cardNameCandidates(lines).isEmpty { lines = readLines(upright, region: nil) }
        return CameraFrame(lines: lines, cardFound: true, art: art)
    }

    /// Pruhy karty shora dolů, zlomky výšky (počátek dole jako ve Vision).
    private static let strips = [(y: 0.86, height: 0.14), (y: 0.36, height: 0.14), (y: 0, height: 0.125)]

    private static func readStrips(_ card: CGImage, context: CIContext) -> [String] {
        let requests = strips.map { strip in
            textRequest(minimumHeight: 0.008, region: CGRect(x: 0, y: strip.y, width: 1, height: strip.height))
        }
        try? VNImageRequestHandler(cgImage: card, options: [:]).perform(requests)
        let found = requests.flatMap(lines)
        let clues = scanClues(found)
        guard clues.collectorLine == nil, clues.number == nil, clues.year == nil, let footer = clearedFooter(card, context: context)
        else { return found }
        // Drobný text dole se nepřečetl: ještě jednou odšuměný a s vyrovnaným jasem.
        let request = textRequest(minimumHeight: 0.04, region: nil)
        try? VNImageRequestHandler(cgImage: footer, options: [:]).perform([request])
        return found + lines(request)
    }

    /// Spodek karty bez zrnění a s jasem roztaženým na celý rozsah. Pevně zvýšený kontrast v šeru
    /// tmavý pruh ještě ztmaví; zvětšení ani doostření nepomohly (měřeno ScanBench).
    private static func clearedFooter(_ card: CGImage, context: CIContext) -> CGImage? {
        let height = CGFloat(card.height) * 0.1
        // CGImage má počátek nahoře.
        guard let strip = card.cropping(to: CGRect(x: 0, y: CGFloat(card.height) - height, width: CGFloat(card.width), height: height)),
              let range = brightnessRange(strip) else { return nil }
        let gain = min(5, 0.85 / (range.light - range.dark))
        let bias = 0.05 - range.dark * gain
        let row = CIVector(x: gain, y: 0, z: 0, w: 0)
        let image = CIImage(cgImage: strip)
        let cleared = image.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 1.5])
            .cropped(to: image.extent)
            .applyingFilter("CIColorControls", parameters: ["inputSaturation": 0])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": row, "inputGVector": row, "inputBVector": row, "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
            ])
        return context.createCGImage(cleared, from: cleared.extent)
    }

    /// Nejtmavší a nejsvětlejší jas pruhu (0–1) bez krajních 3 %, ať ho neurčí odlesk.
    private static func brightnessRange(_ strip: CGImage) -> (dark: CGFloat, light: CGFloat)? {
        let width = 160, height = 24
        var data = [UInt8](repeating: 0, count: width * height)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let small = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0
            ) else { return false }
            small.interpolationQuality = .medium
            small.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        data.sort()
        let light = max(0.15, CGFloat(data[data.count * 97 / 100]) / 255)
        return (min(light - 0.1, CGFloat(data[data.count * 3 / 100]) / 255), light)
    }

    /// Zmenšený obrázek po bodech RGBA pro otisk ilustrace.
    private static func pixels(_ card: CGImage) -> ScanPixels? {
        let width = 244, height = 340
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(card, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? ScanPixels(width: width, height: height, data: data) : nil
    }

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
        let request = textRequest(minimumHeight: 0.015, region: region)
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return lines(request)
    }

    private static func textRequest(minimumHeight: Float, region: CGRect?) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["it-IT", "de-DE", "fr-FR", "es-ES", "pt-BR", "en-US"]
        request.minimumTextHeight = minimumHeight
        if let region { request.regionOfInterest = region }
        return request
    }

    private static func lines(_ request: VNRecognizeTextRequest) -> [String] {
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
    static func cards(inPhoto data: Data, index: ArtIndex?) -> [CameraFrame] {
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
        let frames = cardRectangles(boxes).compactMap { box -> CameraFrame? in
            guard let card = straighten(image, observations[box], context: context) else { return nil }
            let frame = read(card, index: index, context: context)
            return frame.lines.isEmpty && frame.art?.confidence != .high ? nil : frame
        }
        if !frames.isEmpty { return frames }
        guard let whole = context.createCGImage(image, from: image.extent) else { return [] }
        let lines = readLines(whole, region: nil)
        return lines.isEmpty ? [] : [CameraFrame(lines: lines, cardFound: false)]
    }
}
