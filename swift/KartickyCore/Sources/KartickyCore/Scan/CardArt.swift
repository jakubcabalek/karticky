import Foundation

// Rozpoznání karty podle ilustrace (port cardHash.ts): obrázek je stejný ve všech jazycích, takže
// najde i kartu s nečitelným jménem, foil s odleskem nebo japonský tisk. Index `scan-index-v1.bin`
// staví týdně workflow „Scan index“ stejným výpočtem (cardHash.ts), proto se tu nesmí nic změnit
// bez nového souboru indexu.

/// Obrázek karty po bodech RGBA, řádek po řádku (`width * height * 4` bajtů).
public struct ScanPixels: Sendable {
    public var width: Int
    public var height: Int
    public var data: [UInt8]

    public init(width: Int, height: Int, data: [UInt8]) {
        self.width = width
        self.height = height
        self.data = data
    }

    /// Otočený o 180° (karta vzhůru nohama).
    public var upsideDown: ScanPixels {
        var turned = [UInt8](repeating: 0, count: data.count)
        let pixels = width * height
        for pixel in 0..<pixels {
            let from = pixel * 4, to = (pixels - 1 - pixel) * 4
            for channel in 0..<4 { turned[to + channel] = data[from + channel] }
        }
        return ScanPixels(width: width, height: height, data: turned)
    }
}

/// Obdélník ve zlomcích obrázku (0–1, počátek vlevo nahoře).
struct ArtRect {
    var x: Double
    var y: Double
    var w: Double
    var h: Double

    /// Jen vnitřek ilustrace: okraje výřezu se mezi tisky liší, střed malby ne.
    var inner: ArtRect { ArtRect(x: x + w * 0.1, y: y + h * 0.1, w: w * 0.8, h: h * 0.8) }

    static let whole = ArtRect(x: 0, y: 0, w: 1, h: 1)
    /// Kde na srovnané kartě leží ilustrace: rámečky od 2003, starý rámeček, karty bez okraje.
    static let windows = [
        ArtRect(x: 0.08, y: 0.112, w: 0.84, h: 0.445),
        ArtRect(x: 0.1, y: 0.088, w: 0.8, h: 0.4),
        ArtRect(x: 0.06, y: 0.08, w: 0.88, h: 0.54),
    ]
}

/// 512 bitů: 256 vodorovných a 256 svislých rozdílů jasu.
typealias ArtHash = [UInt64]
private let hashWords = 8
private let hashBits = 512

/// Průměrný jas buněk `columns` × `rows` přes `rect` (stejné zaokrouhlení jako v cardHash.ts).
private func sampleGray(_ image: ScanPixels, _ rect: ArtRect, _ columns: Int, _ rows: Int) -> [Double] {
    func clamp(_ value: Double, _ upper: Double) -> Double { min(upper, max(0, value)) }
    let left = clamp(rect.x, 1) * Double(image.width)
    let top = clamp(rect.y, 1) * Double(image.height)
    let width = clamp(rect.w, 1 - clamp(rect.x, 1)) * Double(image.width)
    let height = clamp(rect.h, 1 - clamp(rect.y, 1)) * Double(image.height)
    var out = [Double](repeating: 0, count: columns * rows)
    image.data.withUnsafeBufferPointer { data in
        for row in 0..<rows {
            let y0 = Int(top + Double(row) * height / Double(rows))
            let y1 = max(y0 + 1, min(image.height, Int(top + Double(row + 1) * height / Double(rows))))
            for column in 0..<columns {
                let x0 = Int(left + Double(column) * width / Double(columns))
                let x1 = max(x0 + 1, min(image.width, Int(left + Double(column + 1) * width / Double(columns))))
                var sum = 0.0
                var count = 0
                for y in min(y0, image.height - 1)..<min(y1, image.height) {
                    for x in min(x0, image.width - 1)..<min(x1, image.width) {
                        let i = (y * image.width + x) * 4
                        sum += 0.299 * Double(data[i]) + 0.587 * Double(data[i + 1]) + 0.114 * Double(data[i + 2])
                        count += 1
                    }
                }
                out[row * columns + column] = count > 0 ? sum / Double(count) : 0
            }
        }
    }
    return out
}

func artHash(_ image: ScanPixels, _ rect: ArtRect) -> ArtHash {
    var hash = ArtHash(repeating: 0, count: hashWords)
    func setBit(_ bit: Int) { hash[bit >> 6] |= 1 << UInt64(bit & 63) }
    let horizontal = sampleGray(image, rect, 17, 16)
    for y in 0..<16 {
        for x in 0..<16 where horizontal[y * 17 + x] < horizontal[y * 17 + x + 1] { setBit(y * 16 + x) }
    }
    let vertical = sampleGray(image, rect, 16, 17)
    for y in 0..<16 {
        for x in 0..<16 where vertical[y * 16 + x] < vertical[(y + 1) * 16 + x] { setBit(256 + y * 16 + x) }
    }
    return hash
}

/// Otisky srovnané karty: každý rámeček, mírně posunutý.
func cardArtHashes(_ card: ScanPixels) -> [ArtHash] {
    let shifts = [-0.015, 0, 0.015]
    return ArtRect.windows.flatMap { window in
        shifts.flatMap { dy in
            shifts.map { dx in
                artHash(card, ArtRect(x: window.x + dx, y: window.y + dy, w: window.w, h: window.h).inner)
            }
        }
    }
}

/// Ilustrace nalezená v indexu.
public struct ArtMatch: Hashable, Sendable {
    public enum Confidence: Int, Sendable, Comparable {
        case low, medium, high
        public static func < (lhs: Confidence, rhs: Confidence) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Id printingu na Scryfallu, podle kterého je ilustrace v indexu (jiné tisky mají stejnou).
    public var id: String
    public var confidence: Confidence
    /// Kolik bitů z 512 se liší (nesouvisející obrázky asi polovina).
    public var distance: Int
    /// Karta je na obrázku vzhůru nohama.
    public var upsideDown: Bool

    public init(id: String, confidence: Confidence, distance: Int = 0, upsideDown: Bool = false) {
        self.id = id
        self.confidence = confidence
        self.distance = distance
        self.upsideDown = upsideDown
    }
}

/// Index otisků všech ilustrací. Formát „KSI1“: počet (u32), slov na otisk (u16), rezerva (u16),
/// otisky (64 B), id Scryfallu (16 B) a strany (1 B).
/// Čte se přímo ze souboru: `Data` namapovaná z disku (`.mappedIfSafe`) nezabírá paměť aplikace,
/// systém ji může kdykoli uvolnit a načíst znovu.
public struct ArtIndex: Sendable {
    public static let fileName = "scan-index-v1.bin"
    public let count: Int
    private let file: Data
    private static let header = 12
    /// Kde v souboru začínají id.
    private var idsStart: Int { Self.header + count * hashWords * 8 }

    /// `nil`, když soubor není index nebo má jiný formát.
    public init?(_ file: Data) {
        let start = [UInt8](file.prefix(Self.header))
        guard start.count == Self.header, Array(start[0..<4]) == Array("KSI1".utf8) else { return nil }
        let count = (0..<4).reduce(0) { $0 | Int(start[4 + $1]) << (8 * $1) }
        guard Int(start[8]) | Int(start[9]) << 8 == 16, file.count == Self.header + count * 81 else { return nil }
        self.count = count
        self.file = file
    }

    init(_ entries: [(id: String, hash: ArtHash)]) {
        count = entries.count
        var bytes = Array("KSI1".utf8)
        bytes += (0..<4).map { UInt8(truncatingIfNeeded: entries.count >> (8 * $0)) } + [16, 0, 0, 0]
        for word in entries.flatMap(\.hash) { bytes += (0..<8).map { UInt8(truncatingIfNeeded: word >> UInt64(8 * $0)) } }
        for entry in entries {
            let hex = Array(entry.id.filter { $0 != "-" })
            bytes += stride(from: 0, to: 32, by: 2).map { UInt8(String(hex[$0...($0 + 1)]), radix: 16) ?? 0 }
        }
        bytes += [UInt8](repeating: 0, count: entries.count)
        file = Data(bytes)
    }

    /// Nejbližší ilustrace ke srovnané kartě; když na výšku nic nesedí, zkusí ji i vzhůru nohama.
    public func match(_ card: ScanPixels) -> ArtMatch? {
        let upright = best(cardArtHashes(card))
        if let upright, upright.confidence > .low { return upright }
        if var turned = best(cardArtHashes(card.upsideDown)), turned.confidence > .low {
            turned.upsideDown = true
            return turned
        }
        return upright
    }

    /// Nejlepší shoda a odstup od druhé nejlepší karty (hranice jako `matchConfidence` v cardHash.ts).
    func best(_ queries: [ArtHash]) -> ArtMatch? {
        guard count > 0, !queries.isEmpty else { return nil }
        let flat = queries.flatMap { $0 }
        var first = (index: -1, distance: hashBits + 1), second = (index: -1, distance: hashBits + 1)
        file.withUnsafeBytes { stored in
            flat.withUnsafeBufferPointer { wanted in
                for entry in 0..<count {
                    let base = Self.header + entry * hashWords * 8
                    var closest = hashBits
                    var query = 0
                    while query < wanted.count {
                        var distance = 0
                        for word in 0..<hashWords {
                            let bits = UInt64(littleEndian: stored.loadUnaligned(fromByteOffset: base + word * 8, as: UInt64.self))
                            distance += (bits ^ wanted[query + word]).nonzeroBitCount
                        }
                        if distance < closest { closest = distance }
                        query += hashWords
                    }
                    guard closest < second.distance else { continue }
                    if first.index >= 0, sameId(first.index, entry, in: stored) {
                        // Druhá strana téže karty není soupeř.
                        if closest < first.distance { first = (entry, closest) }
                    } else if closest < first.distance {
                        second = first
                        first = (entry, closest)
                    } else {
                        second = (entry, closest)
                    }
                }
            }
        }
        let gap = (second.index >= 0 ? second.distance : hashBits / 2) - first.distance
        let confidence: ArtMatch.Confidence = first.distance <= 110 && gap >= 40 ? .high
            : first.distance <= 150 && gap >= 20 ? .medium : .low
        return ArtMatch(id: id(first.index), confidence: confidence, distance: first.distance)
    }

    private func sameId(_ lhs: Int, _ rhs: Int, in stored: UnsafeRawBufferPointer) -> Bool {
        (0..<16).allSatisfy { stored[idsStart + lhs * 16 + $0] == stored[idsStart + rhs * 16 + $0] }
    }

    func id(_ entry: Int) -> String {
        let start = file.startIndex + idsStart + entry * 16
        let hex = file[start..<(start + 16)].map { byte in
            let text = String(byte, radix: 16)
            return text.count == 1 ? "0" + text : text
        }.joined()
        let parts = [8, 4, 4, 4, 12]
        var rest = Substring(hex)
        return parts.map { length in
            defer { rest = rest.dropFirst(length) }
            return String(rest.prefix(length))
        }.joined(separator: "-")
    }
}
