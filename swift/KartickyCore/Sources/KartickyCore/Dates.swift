import Foundation

// Data jako text ve tvaru z JavaScriptu (`Date.toISOString()`), jak je mají uložená data.
// Jedno místo pro celé KartickyCore: knihovna, počítadlo, zápasy i skenování čtou datum stejně.

// Formáty se vytvoří jednou: `recordDeletions` čte datum každého smazaného záznamu při každé změně
// a řazení zápasů čte dvě data při každém porovnání.
private let isoWithFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
private let isoPlain = Date.ISO8601FormatStyle()

/// Datum ve tvaru z JavaScriptu (`toISOString`), s milisekundami i bez nich.
public func parseISODate(_ text: String) -> Date? {
    (try? isoWithFraction.parse(text)) ?? (try? isoPlain.parse(text))
}

/// Jen tvar s milisekundami („2026-11-17T12:00:00.000Z“), jak ho zapisuje aplikace.
public func parseISODateWithFraction(_ text: String) -> Date? {
    try? isoWithFraction.parse(text)
}

/// `Date.parse` z JavaScriptu pro texty ISO 8601: milisekundy od roku 1970, `nil` místo NaN.
func parseDate(_ text: String) -> Double? {
    parseISODate(text).map { $0.timeIntervalSince1970 * 1000 }
}

/// `Date.toISOString()`: UTC s milisekundami. Tak zapisuje časová razítka celá aplikace.
public func isoString(_ date: Date) -> String {
    isoWithFraction.format(date)
}

/// Přesně tvar `Date.toISOString()`: „2026-11-17T12:00:00.000Z“ (24 znaků, UTC, milisekundy).
/// Taková data jdou porovnat jako text (stejné pořadí jako čas).
func isCanonicalISO(_ text: String) -> Bool {
    let utf8 = text.utf8
    guard utf8.count == 24 else { return false }
    for (index, byte) in utf8.enumerated() {
        switch index {
        case 4, 7: guard byte == UInt8(ascii: "-") else { return false }
        case 10: guard byte == UInt8(ascii: "T") else { return false }
        case 13, 16: guard byte == UInt8(ascii: ":") else { return false }
        case 19: guard byte == UInt8(ascii: ".") else { return false }
        case 23: guard byte == UInt8(ascii: "Z") else { return false }
        default: guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) else { return false }
        }
    }
    return true
}
