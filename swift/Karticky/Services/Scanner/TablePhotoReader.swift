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
        /// Ilustrace nalezená v indexu (určí kartu i bez čitelného textu; vzhůru nohama už je text otočený).
        var art: ArtMatch?
        /// Vykukující karta zastrčená pod jinou (aura, vybavení): index obdélníku té karty.
        var tuckedUnder: Int?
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
        /// U kusu karty (ilustrace, textové pole) hledat v okolí obrys celé karty.
        var refineParts = true
        /// Hledat karty zastrčené pod kartou (vykukující proužek se jménem za kratší hranou).
        var tucked = true
        /// Jak dlouhý proužek za hranou karty se čte (část délky karty).
        var tuckedStrip: CGFloat = 0.22
    }

    /// Čtyřúhelník karty v souřadnicích Vision celé fotky (0–1, počátek vlevo dole).
    struct Quad: Sendable {
        var topLeft: CGPoint
        var topRight: CGPoint
        var bottomLeft: CGPoint
        var bottomRight: CGPoint
        var confidence: Double

        var bounds: PhotoRectangle {
            let left = min(topLeft.x, topRight.x, bottomLeft.x, bottomRight.x)
            let right = max(topLeft.x, topRight.x, bottomLeft.x, bottomRight.x)
            let bottom = min(topLeft.y, topRight.y, bottomLeft.y, bottomRight.y)
            let top = max(topLeft.y, topRight.y, bottomLeft.y, bottomRight.y)
            return PhotoRectangle(x: left, y: bottom, width: right - left, height: top - bottom, confidence: confidence)
        }
    }

    /// `index`: index ilustrací; bez něj se karty určují jen z textu.
    static func read(_ data: Data, index: ArtIndex? = nil, settings: Settings = Settings()) -> Result {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return Result(cards: [], rectangles: [], aspect: 1)
        }
        let context = CIContext()
        let found = quads(in: image, settings: settings)
        let aspect = image.extent.height > 0 ? image.extent.width / image.extent.height : 1
        var distinct = distinctRectangles(found.map(\.bounds)).map { found[$0] }
        // Kus karty (jen ilustrace nebo textové pole): v okolí hledat obrys celé karty znovu.
        let parts = cardParts(distinct.map(\.bounds), imageAspect: aspect)
        if settings.refineParts {
            for index in parts.partial.sorted() {
                if let whole = refine(distinct[index], typicalLong: parts.typicalLong, in: image, aspect: aspect, settings: settings) {
                    distinct[index] = whole
                }
            }
            distinct = distinctRectangles(distinct.map(\.bounds)).map { distinct[$0] }
        }
        let rectangles = distinct.map(\.bounds)
        let spots = tableSpots(rectangles, imageAspect: aspect)
        var cards = spots.compactMap { spot -> Card? in
            guard let card = straighten(image, distinct[spot.index], height: settings.readHeight, context: context) else { return nil }
            return readCard(card, at: spot, index: index, context: context)
        }
        var allRectangles = rectangles
        if settings.tucked {
            for spot in spots {
                for strip in strips(of: distinct[spot.index], length: settings.tuckedStrip, aspect: aspect) {
                    // Proužek přes jinou nalezenou kartu není zastrčená karta.
                    let bounds = strip.quad.bounds
                    let covered = rectangles.indices.contains { other in
                        other != spot.index && bounds.overlap(in: rectangles[other]) > 0.4
                    }
                    guard !covered, let image = straighten(
                        image, strip.quad, height: settings.readHeight / 3, portrait: false, context: context
                    ) else { continue }
                    let (lines, flipped) = readBothWays(image, context: context)
                    guard !cardNameCandidates(lines).isEmpty || !cardNameCandidates(flipped).isEmpty,
                          !looksLikeCardFooter(lines + flipped) else { continue }
                    allRectangles.append(strip.card)
                    cards.append(Card(
                        index: allRectangles.count - 1, seat: spot.seat, tapped: false,
                        lines: lines, flipped: flipped, tuckedUnder: spot.index
                    ))
                }
            }
        }
        return Result(cards: cards, rectangles: allRectangles, aspect: aspect)
    }

    /// Celá karta: s jistou shodou ilustrace text jako skener (ilustrace pozná i otočenou kartu),
    /// jinak text v obou otočeních.
    private static func readCard(_ card: CGImage, at spot: TableSpot, index: ArtIndex?, context: CIContext) -> Card {
        // Index vrátí nejbližší ilustraci vždycky; slabá shoda bývá na stole špatně (i otočení),
        // proto se jí neřídí a čte se text v obou otočeních.
        if let index {
            let frame = CardImageReader.read(card, index: index, context: context)
            if let art = frame.art, art.confidence > .low {
                return Card(index: spot.index, seat: spot.seat, tapped: spot.tapped, lines: frame.lines, flipped: [], art: art)
            }
        }
        let (lines, flipped) = readBothWays(card, context: context)
        return Card(index: spot.index, seat: spot.seat, tapped: spot.tapped, lines: lines, flipped: flipped)
    }

    /// Text karty tak, jak je, a otočené vzhůru nohama.
    private static func readBothWays(_ card: CGImage, context: CIContext) -> (lines: [String], flipped: [String]) {
        (CardImageReader.readLines(card, region: nil), readFlipped(card, context: context))
    }

    private static func readFlipped(_ card: CGImage, context: CIContext) -> [String] {
        let turned = CIImage(cgImage: card).oriented(.down)
        return context.createCGImage(turned, from: turned.extent).map { CardImageReader.readLines($0, region: nil) } ?? []
    }

    /// Hrana karty a k ní protější body.
    private struct Edge {
        var first: CGPoint
        var second: CGPoint
        var firstOpposite: CGPoint
        var secondOpposite: CGPoint
    }

    /// Proužky za oběma kratšími hranami karty (kde vykukuje zastrčená aura nebo vybavení) a odhad
    /// obdélníku zastrčené karty (stejně velká, posunutá o délku proužku).
    static func strips(of quad: Quad, length: CGFloat, aspect: Double) -> [(quad: Quad, card: PhotoRectangle)] {
        // Body v pixelových poměrech (x × aspect), ať jsou délky stran srovnatelné.
        func scaled(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * aspect, y: point.y) }
        func unscaled(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x / aspect, y: point.y) }
        func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat { hypot(lhs.x - rhs.x, lhs.y - rhs.y) }
        let topLeft = scaled(quad.topLeft), topRight = scaled(quad.topRight)
        let bottomLeft = scaled(quad.bottomLeft), bottomRight = scaled(quad.bottomRight)
        // Kratší hrany a k nim protější body (po obvodu: TL, TR, BR, BL).
        let edges: [Edge]
        if distance(topLeft, topRight) < distance(topLeft, bottomLeft) {
            edges = [
                Edge(first: topLeft, second: topRight, firstOpposite: bottomLeft, secondOpposite: bottomRight),
                Edge(first: bottomRight, second: bottomLeft, firstOpposite: topRight, secondOpposite: topLeft)
            ]
        } else {
            edges = [
                Edge(first: topRight, second: bottomRight, firstOpposite: topLeft, secondOpposite: bottomLeft),
                Edge(first: bottomLeft, second: topLeft, firstOpposite: bottomRight, secondOpposite: topRight)
            ]
        }
        return edges.map { edge in
            let (first, second) = (edge.first, edge.second)
            let (firstOpposite, secondOpposite) = (edge.firstOpposite, edge.secondOpposite)
            // Ven od karty: od protější hrany přes tuto hranu dál.
            let outward = CGPoint(x: first.x - firstOpposite.x, y: first.y - firstOpposite.y)
            func along(_ point: CGPoint, _ factor: CGFloat) -> CGPoint {
                CGPoint(x: point.x + outward.x * factor, y: point.y + outward.y * factor)
            }
            // Proužek začíná kousek za hranou (ať do něj nevleze jméno spodní karty).
            let inner = (along(first, 0.02), along(second, 0.02))
            let outer = (along(first, length), along(second, length))
            let strip = oriented(Quad(
                topLeft: unscaled(outer.0), topRight: unscaled(outer.1),
                bottomLeft: unscaled(inner.0), bottomRight: unscaled(inner.1), confidence: quad.confidence
            ))
            let shift = length
            let card = Quad(
                topLeft: unscaled(along(first, shift)), topRight: unscaled(along(second, shift)),
                bottomLeft: unscaled(along(firstOpposite, shift)), bottomRight: unscaled(along(secondOpposite, shift)),
                confidence: quad.confidence
            ).bounds
            return (strip, card)
        }
    }

    /// Rohy po směru hodinových ručiček (TL → TR → BR), jinak by srovnaný obrázek byl zrcadlově.
    private static func oriented(_ quad: Quad) -> Quad {
        let right = CGPoint(x: quad.topRight.x - quad.topLeft.x, y: quad.topRight.y - quad.topLeft.y)
        let down = CGPoint(x: quad.bottomRight.x - quad.topRight.x, y: quad.bottomRight.y - quad.topRight.y)
        // Souřadnice Vision mají y nahoru: po směru hodinových ručiček je vektorový součin záporný.
        guard right.x * down.y - right.y * down.x > 0 else { return quad }
        var mirrored = quad
        swap(&mirrored.topLeft, &mirrored.topRight)
        swap(&mirrored.bottomLeft, &mirrored.bottomRight)
        return mirrored
    }

    /// Obdélníky s poměrem karty na celé fotce i ve výřezech, přepočtené na souřadnice celé fotky.
    /// Celá karta kolem kusu `part`: obdélník v okolí (čtverec 1,4 × delší strana karty) se středem
    /// kusu uvnitř a velikostí běžné karty; `nil`, když se žádný nenajde.
    static func refine(_ part: Quad, typicalLong: Double, in image: CIImage, aspect: Double, settings: Settings) -> Quad? {
        let bounds = part.bounds
        let centerX: Double = bounds.x + bounds.width / 2
        let centerY: Double = bounds.y + bounds.height / 2
        let side: Double = typicalLong * 1.4
        let width: Double = min(1, side / aspect)
        let height: Double = min(1, side)
        let left: Double = min(max(0, centerX - width / 2), 1 - width)
        let bottom: Double = min(max(0, centerY - height / 2), 1 - height)
        let region = CGRect(x: left, y: bottom, width: width, height: height)
        var local = settings
        local.minimumSize = 0.4
        func long(_ rectangle: PhotoRectangle) -> Double { max(rectangle.width * aspect, rectangle.height) }
        return detect(in: image, region: region, settings: local).filter { quad in
            let candidate = quad.bounds
            let ratio = long(candidate) / max(typicalLong, 0.0001)
            return ratio > 0.8 && ratio < 1.3
                && centerX > candidate.x && centerX < candidate.x + candidate.width
                && centerY > candidate.y && centerY < candidate.y + candidate.height
        }.max { $0.confidence < $1.confidence }
    }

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
    static func straighten(_ image: CIImage, _ quad: Quad, height: CGFloat, portrait: Bool = true, context: CIContext) -> CGImage? {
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
        if portrait, card.extent.width > card.extent.height { card = card.oriented(.right) }
        // Úzký proužek by se podle výšky natáhl do šířky přes limit textury (16 384 px).
        let longest = max(1, card.extent.width, card.extent.height)
        let scale = min(height / max(1, card.extent.height), height * 3 / longest)
        if scale > 1 {
            card = card.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])
        }
        return context.createCGImage(card, from: card.extent.integral)
    }
}
