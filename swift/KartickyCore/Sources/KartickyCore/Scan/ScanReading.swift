import Foundation

/// Všechno, co se z karty přečetlo: z jedné fotky, nebo dohromady z několika snímků kamery.
public struct ScanReading: Sendable {
    /// Kandidáti na jméno, nejpravděpodobnější první.
    var names: [String]
    /// Celý text (jazyk z typového řádku a písma).
    var text: String
    var clues: ScanClues
    var art: ArtMatch?

    /// Jedna karta z jednoho obrázku; řádky OCR shora dolů.
    public init(lines: [String], art: ArtMatch? = nil) {
        names = cardNameCandidates(lines)
        text = lines.joined(separator: "\n")
        clues = scanClues(lines)
        self.art = art
    }

    /// Snímky téže karty: u každé stopy vyhraje, co se přečetlo nejčastěji.
    init(_ sightings: [ScanSighting]) {
        let candidates = sightings.map { cardNameCandidates($0.lines) }
        let first = candidates.compactMap(\.first)
        var ranked: [String] = []
        var rest = first
        while let next = mostCommon(rest)?.value, ranked.count < 3 {
            ranked.append(next)
            rest.removeAll { $0 == next }
        }
        if ranked.count < 3, let second = mostCommon(candidates.compactMap { $0.dropFirst().first })?.value, !ranked.contains(second) {
            ranked.append(second)
        }
        names = ranked
        text = sightings.flatMap(\.lines).joined(separator: "\n")

        let all = sightings.map(\.clues)
        let line = mostCommon(all.compactMap(\.collectorLine))?.value
        clues = ScanClues(
            collectorLine: line, number: mostCommon(all.compactMap(\.number))?.value, year: mostCommon(all.compactMap(\.year))?.value,
            footer: all.map(\.footer).joined(separator: " "),
            // Hvězdička foilu se snadno přečte jako tečka, opačně skoro nikdy.
            foil: line == nil ? nil : all.contains { $0.foil == true }
        )
        art = sightings.compactMap(\.art).min { $0.distance < $1.distance }
    }
}

/// Jména, která můžou být na kartě vytištěná (obě strany, překlad, jiné jméno u Universes Beyond).
func scanNames(_ card: CardPrinting) -> [String] {
    [card.name, card.printedName, card.flavorName].compactMap { $0 }.flatMap { name in
        let sides = name.components(separatedBy: " // ")
        return sides.count > 1 ? [name] + sides : [name]
    }
}
