import CoreImage
import Foundation
import KartickyCore
import Vision

/// Skener před přepracováním (commit 08dba8d): snímky Full HD, první obdélník, text celé karty,
/// 2 stejné snímky s číslem nebo 3 se jménem, dohledání z posledního snímku.
struct Pipeline {
    static let title = "původní"
    static func isGuess(_ result: ScanIdentification) -> Bool { false }
    static let interval = 0.25
    private var live = LiveScanState()
    private var lines: [String] = []
    private(set) var foundCard = false
    private(set) var trace: [String] = []
    private let context = CIContext()

    init(index: Data?) {}

    mutating func start() {
        live = LiveScanState()
        lines = []
        trace = []
    }

    mutating func see(_ image: CIImage, now: Double) -> Bool {
        let half = image.transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.6
        request.maximumAspectRatio = 0.85
        request.minimumSize = 0.3
        request.minimumConfidence = 0.6
        request.quadratureTolerance = 25
        request.maximumObservations = 1
        try? VNImageRequestHandler(ciImage: half, options: [:]).perform([request])
        foundCard = false
        if let card = request.results?.first, let straight = straighten(half, card) {
            foundCard = true
            lines = read(straight, region: nil)
        } else if let whole = context.createCGImage(half, from: half.extent) {
            lines = read(whole, region: CGRect(x: 0.15, y: 0.2, width: 0.7, height: 0.6))
        }
        trace.append("karta \(foundCard): " + lines.joined(separator: " | "))
        let seen = recogniseFrame(lines: lines)
        let step = liveStep(live, key: seen.key, strength: seen.strength, now: now, cardInFrame: foundCard && !lines.isEmpty)
        live = step.state
        return step.accept
    }

    func identify(_ cards: Cards) async -> ScanIdentification {
        let lookup = ScanLookup(
            bySetNumber: { cards.bySetNumber($0, $1, $2) }, byName: { cards.byName($0, $1, $2) }, fuzzy: { _ in nil },
            printings: { cards.printings($0) }
        )
        return await identifyScan(lines: lines, lookup: lookup)
    }

    private func straighten(_ image: CIImage, _ card: VNRectangleObservation) -> CGImage? {
        let size = image.extent.size
        let corner = { (point: CGPoint) in CIVector(x: point.x * size.width, y: point.y * size.height) }
        var straight = image.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": corner(card.topLeft), "inputTopRight": corner(card.topRight),
            "inputBottomLeft": corner(card.bottomLeft), "inputBottomRight": corner(card.bottomRight)
        ])
        if straight.extent.width > straight.extent.height { straight = straight.oriented(.right) }
        return context.createCGImage(straight, from: straight.extent)
    }

    private func read(_ image: CGImage, region: CGRect?) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["it-IT", "de-DE", "fr-FR", "es-ES", "pt-BR", "en-US"]
        request.minimumTextHeight = 0.015
        if let region { request.regionOfInterest = region }
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).filter { ($0.topCandidates(1).first?.confidence ?? 0) > 0.3 }
            .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            .compactMap { $0.topCandidates(1).first?.string }
    }
}
