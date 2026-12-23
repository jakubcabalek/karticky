import Foundation

/// Odstup mezi dotazy na jednu službu (Scryfall 100 ms, EDHREC sekunda). Místo ve frontě se zabere
/// hned při `reserve`, takže i souběžné dotazy jdou po sobě a žádné dva neodejdou naráz.
public struct RequestPacer: Sendable {
    public let pace: Duration
    private var lastTurn: ContinuousClock.Instant?

    public init(pace: Duration) {
        self.pace = pace
    }

    /// Kdy smí odejít další dotaz: teď, nebo `pace` po předchozím.
    public mutating func reserve(now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant {
        let turn = lastTurn.map { max($0.advanced(by: pace), now) } ?? now
        lastTurn = turn
        return turn
    }
}
