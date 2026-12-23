import Foundation

/// Všechno, co se z karty přečetlo: z jedné fotky, nebo dohromady z několika snímků kamery.
public struct ScanReading: Sendable {
    /// Kandidáti na jméno, nejpravděpodobnější první.
    var names: [String]
    /// Celý text (jazyk z typového řádku a písma).
    var text: String
    var clues: ScanClues
    /// Přečtené řádky edice, nejčastější první: když první na Scryfallu není, zkusí se další.
    var collectorLines: [CollectorLine]
    var art: ArtMatch?

    /// Jedna karta z jednoho obrázku; řádky OCR shora dolů.
    public init(lines: [String], art: ArtMatch? = nil) {
        names = cardNameCandidates(lines)
        text = lines.joined(separator: "\n")
        clues = scanClues(lines)
        collectorLines = clues.collectorLine.map { [$0] } ?? []
        self.art = art
    }

    /// Snímky téže karty: u každé stopy vyhraje, co se přečetlo nejčastěji.
    init(_ sightings: [ScanSighting]) {
        let candidates = sightings.map { cardNameCandidates($0.lines) }
        let first = candidates.compactMap(\.first)
        var ranked = byFrequency(first, limit: 3)
        if ranked.count < 3, let second = mostCommon(candidates.compactMap { $0.dropFirst().first })?.value, !ranked.contains(second) {
            ranked.append(second)
        }
        names = ranked
        text = sightings.flatMap(\.lines).joined(separator: "\n")

        let all = sightings.map(\.clues)
        collectorLines = byFrequency(all.compactMap(\.collectorLine), limit: 3)
        let line = collectorLines.first
        clues = ScanClues(
            collectorLine: line, set: mostCommon(all.compactMap(\.set))?.value, lang: mostCommon(all.compactMap(\.lang))?.value,
            number: mostCommon(all.compactMap(\.number))?.value, year: mostCommon(all.compactMap(\.year))?.value,
            footer: all.map(\.footer).joined(separator: " "),
            // Hvězdička foilu se snadno přečte jako tečka, opačně skoro nikdy.
            foil: line == nil ? nil : all.contains { $0.foil == true }
        )
        art = sightings.compactMap(\.art).min { $0.distance < $1.distance }
    }
}

private func byFrequency<Value: Hashable>(_ values: [Value], limit: Int) -> [Value] {
    var result: [Value] = []
    var rest = values
    while let next = mostCommon(rest)?.value, result.count < limit {
        result.append(next)
        rest.removeAll { $0 == next }
    }
    return result
}

/// Jména, která můžou být na kartě vytištěná (obě strany, překlad, jiné jméno u Universes Beyond).
func scanNames(_ card: CardPrinting) -> [String] {
    [card.name, card.printedName, card.flavorName].compactMap { $0 }.flatMap { name in
        let sides = name.components(separatedBy: " // ")
        return sides.count > 1 ? [name] + sides : [name]
    }
}
