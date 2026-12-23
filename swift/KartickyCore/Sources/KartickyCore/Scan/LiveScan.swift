import Foundation

// Skenování bez focení. Kamera čte několik snímků za vteřinu; stopy ze snímků téže karty (jméno, řádek
// se sběratelským číslem, ilustrace) se sčítají, takže stačí, aby se každá povedla přečíst jednou.
// Karta je přečtená, jakmile se dvě nezávislé stopy shodnou nebo se jedna zopakuje.
//
// Po přečtení je skener zamčený na té kartě, ať se nezapíše dvakrát. Odemkne se dvěma způsoby:
// rámeček je `liveScanGoneSeconds` prázdný (pak jde přečíst i další kus stejné karty), nebo se na
// kartu položí jiná (`onTop`): karty se tak dají skládat na hromádku bez vyndávání.

/// Tak dlouho musí být rámeček prázdný, aby šel přečíst další kus stejné karty.
public let liveScanGoneSeconds: TimeInterval = 1.5

/// Co ukazuje jeden snímek kamery.
public struct ScanSighting: Sendable {
    public let lines: [String]
    public let art: ArtMatch?
    /// Kamera vidí kartu (i když text nejde přečíst).
    public let cardInFrame: Bool
    /// Jméno po `foldScanText`, aspoň 4 písmena.
    let name: String?
    let clues: ScanClues

    public init(lines: [String], art: ArtMatch? = nil, cardInFrame: Bool = false) {
        self.lines = lines
        self.art = art
        self.cardInFrame = cardInFrame
        name = cardNameCandidates(lines).first.map(foldScanText).flatMap { $0.count >= 4 ? $0 : nil }
        clues = scanClues(lines)
    }

    /// Edice a číslo bez jazyka (jazyk OCR plete a karta je to stejná).
    var edition: String? { clues.collectorLine.map { "\($0.set)/\($0.number)" } }
    var sureArt: String? { art?.confidence == .high ? art?.id : nil }
    var likelyArt: String? { (art?.confidence ?? .low) > .low ? art?.id : nil }

    /// Snímek nese aspoň jednu stopu, podle které jde kartu poznat.
    public var isReadable: Bool { name != nil || edition != nil || likelyArt != nil }
}

/// Přečtená karta z živé kamery.
public struct LiveRead: Sendable {
    public var reading: ScanReading
    /// Položená na předchozí kartu bez prázdného rámečku. Stejná karta jako předchozí je pak jen
    /// chybné čtení, ne další kus.
    public var onTop: Bool
}

public struct LiveScanner: Sendable {
    /// Co se ví o kartě, na které je skener zamčený.
    private struct Known {
        var names: [String] = []
        var editions: Set<String> = []
        var arts: Set<String> = []
    }

    private var known: Known?
    private var group: [ScanSighting] = []
    private var lastSeen: TimeInterval = 0

    public init() {}

    /// Karta je přečtená a pořád leží v rámečku.
    public var isLocked: Bool { known != nil }

    /// Jeden snímek; vrátí kartu ve chvíli, kdy je přečtená.
    public mutating func see(_ sighting: ScanSighting, now: TimeInterval) -> LiveRead? {
        let present = sighting.isReadable || sighting.cardInFrame
        let away = now - lastSeen
        if present { lastSeen = now }
        if let known {
            if !present {
                if away >= liveScanGoneSeconds { reset() }
                return nil
            }
            return seeOver(known, sighting)
        }
        guard sighting.isReadable else {
            if away > 0.7 { group = [] }
            return nil
        }
        // Jiná karta než v předchozích snímcích: začíná se znovu.
        if let last = group.last, !Self.canBeSame(last, sighting) { group = [] }
        add(sighting)
        return Self.isReady(group) ? accept(onTop: false) : nil
    }

    /// Kartu se nepodařilo dohledat: ať ji jde hned zkusit znovu.
    public mutating func reset() {
        known = nil
        group = []
    }

    /// Doplní jména a číslo dohledané karty, ať se podle nich pozná i z dalších snímků.
    public mutating func learn(_ card: CardPrinting) {
        guard known != nil else { return }
        known?.names += scanNames(card).map(foldScanText)
        known?.editions.insert("\(card.set)/\(card.collectorNumber)")
    }

    /// Snímek, když je skener zamčený: stejná karta, nebo jiná položená na ni?
    private mutating func seeOver(_ known: Known, _ sighting: ScanSighting) -> LiveRead? {
        let name = sighting.name.map { name in known.names.map { nameSimilarity(name, $0) }.max() ?? 0 }
        let knownArt = sighting.sureArt.map(known.arts.contains)
        let knownEdition = sighting.edition.map(known.editions.contains)
        if (name ?? 0) >= 0.75 || knownArt == true || knownEdition == true {
            group = []
            // Doplní stopu, která při přečtení chyběla.
            if known.arts.isEmpty, let art = sighting.sureArt { self.known?.arts = [art] }
            if known.editions.isEmpty, let edition = sighting.edition { self.known?.editions = [edition] }
            return nil
        }
        // Samotné jiné jméno nestačí: při odlesku se jako jméno přečte třeba řádek pravidel.
        let otherArt = knownArt == false && (!known.arts.isEmpty || name != nil)
        let otherEdition = knownEdition == false && name != nil
        guard otherArt || otherEdition else { return nil }
        if let last = group.last, !Self.canBeSame(last, sighting) { group = [] }
        add(sighting)
        guard group.count >= 2, Self.isReady(group) else { return nil }
        return accept(onTop: true)
    }

    private mutating func add(_ sighting: ScanSighting) {
        group.append(sighting)
        if group.count > 8 { group.removeFirst() }
    }

    private mutating func accept(onTop: Bool) -> LiveRead {
        known = Known(
            names: group.compactMap(\.name), editions: Set(group.compactMap(\.edition)), arts: Set(group.compactMap(\.sureArt))
        )
        let reading = ScanReading(group)
        group = []
        return LiveRead(reading: reading, onTop: onTop)
    }

    /// Dva snímky můžou být stejná karta: nic si neodporuje, nebo se shodnou v ilustraci či čísle.
    private static func canBeSame(_ lhs: ScanSighting, _ rhs: ScanSighting) -> Bool {
        if let left = lhs.sureArt, let right = rhs.sureArt { return left == right }
        if let left = lhs.edition, left == rhs.edition { return true }
        if let left = lhs.likelyArt, left == rhs.likelyArt { return true }
        guard let left = lhs.name, let right = rhs.name else { return true }
        return nameSimilarity(left, right) >= 0.75
    }

    private static func isReady(_ group: [ScanSighting]) -> Bool {
        let editions = mostCommon(group.compactMap(\.edition))?.count ?? 0
        let sure = mostCommon(group.compactMap(\.sureArt))?.count ?? 0
        let likely = mostCommon(group.compactMap(\.likelyArt))?.count ?? 0
        let latest = group.last { $0.name != nil }?.name
        let names = latest.map { latest in group.count { $0.name.map { nameSimilarity($0, latest) >= 0.8 } ?? false } } ?? 0

        if editions >= 2 || (editions == 1 && sure >= 1 && names >= 1) { return true }
        let sureCard = (sure >= 1 && names >= 1) || sure >= 2 || names >= 3 || (likely >= 2 && names >= 2)
        guard sureCard else { return false }
        // Karta je jasná, edice ještě ne: chvilku počkat na řádek dole. Starší karty ho nemají,
        // u nich stačí číslo nebo rok.
        return editions >= 1 || group.count >= 3 || group.contains { $0.clues.number != nil || ($0.clues.year ?? 9999) < 2014 }
    }
}

/// Nejčastější hodnota; při shodě ta, která přišla dřív.
func mostCommon<Value: Hashable>(_ values: [Value]) -> (value: Value, count: Int)? {
    var counts: [Value: Int] = [:]
    for value in values { counts[value, default: 0] += 1 }
    guard let top = counts.values.max(), let value = values.first(where: { counts[$0] == top }) else { return nil }
    return (value, top)
}
