import Foundation

/// Stažený soubor v `Caches`, který platí jen omezenou dobu od zápisu (EDHREC, šance v boosterech).
public struct FreshFile: Sendable {
    public let url: URL
    public let maxAge: TimeInterval

    public init(_ url: URL, maxAge: TimeInterval) {
        self.url = url
        self.maxAge = maxAge
    }

    /// Soubor existuje a je mladší než `maxAge`.
    public func isFresh(now: Date = Date()) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        guard let modified = attributes?[.modificationDate] as? Date else { return false }
        return now.timeIntervalSince(modified) < maxAge
    }

    /// Obsah, dokud platí; jinak `nil`.
    public func freshData(now: Date = Date()) -> Data? {
        isFresh(now: now) ? try? Data(contentsOf: url) : nil
    }

    /// Zapíše soubor atomicky (i se složkou). Je to jen cache: když zápis selže, příště se stáhne znovu.
    public func store(_ data: Data) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
