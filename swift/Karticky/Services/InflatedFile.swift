import Foundation

/// Rozbalený obsah staženého souboru (zlib) bez držení v paměti: rozbalí se jednou vedle něj (`….raw`)
/// a pak se jen mapuje z disku. Systém takové stránky umí kdykoli uvolnit a načíst znovu.
enum InflatedFile {
    /// `nil`, když soubor není nebo nejde rozbalit.
    static func read(_ packed: URL) -> Data? {
        let raw = packed.deletingPathExtension().appendingPathExtension("raw")
        if let made = modified(raw), let source = modified(packed), made >= source, let data = map(raw) { return data }
        guard let data = try? Data(contentsOf: packed),
              let inflated = try? (data as NSData).decompressed(using: .zlib) as Data else { return nil }
        // Plný disk: použije se kopie v paměti.
        guard (try? inflated.write(to: raw, options: .atomic)) != nil else { return inflated }
        return map(raw) ?? inflated
    }

    private static func map(_ url: URL) -> Data? { try? Data(contentsOf: url, options: .mappedIfSafe) }

    private static func modified(_ url: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return attributes?[.modificationDate] as? Date
    }
}
