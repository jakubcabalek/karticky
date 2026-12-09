import Foundation

// Skenování bez focení (port liveScan.ts): kamera čte kartu několikrát za vteřinu a karta je
// „přečtená“, když se stejná karta pozná ve víc snímcích za sebou (2 snímky s řádkem se
// sběratelským číslem, 3 podle jména). Stejná karta se znovu nepřečte, dokud na chvíli nezmizí
// z kamery, takže jde přikládat jednu kartu po druhé (a druhý kus stejné karty po odložení).

public enum ScanStrength: String, Sendable { case high, medium, low }

public struct LiveScanState: Sendable, Hashable {
    public var candidate: String?
    public var hits = 0
    public var accepted: String?
    public var lastSeen: TimeInterval = 0

    public init() {}
}

/// Tak dlouho pryč, a stejnou kartu jde přečíst znovu (další kus).
public let liveScanGoneSeconds: TimeInterval = 1.2

/// Dva klíče snímků jsou stejná karta: stejný řádek, nebo skoro stejné jméno (OCR kolísá o písmeno).
public func sameLiveKey(_ lhs: String?, _ rhs: String?) -> Bool {
    guard let lhs, let rhs else { return false }
    if lhs == rhs { return true }
    guard lhs.hasPrefix("name:"), rhs.hasPrefix("name:") else { return false }
    return nameSimilarity(String(lhs.dropFirst(5)), String(rhs.dropFirst(5))) >= 0.8
}

public func liveStep(_ state: LiveScanState, key: String?, strength: ScanStrength, now: TimeInterval) -> (state: LiveScanState, accept: Bool) {
    var next = state
    guard let key, strength != .low else {
        if now - state.lastSeen > liveScanGoneSeconds { next.accepted = nil }
        next.candidate = nil
        next.hits = 0
        return (next, false)
    }
    next.hits = sameLiveKey(key, state.candidate) ? state.hits + 1 : 1
    next.candidate = key
    next.lastSeen = now
    let accept = next.hits >= (strength == .high ? 2 : 3) && !sameLiveKey(key, state.accepted)
    if accept { next.accepted = key }
    return (next, accept)
}

/// Co ukazuje jeden snímek: řádek se sběratelským číslem je nejjistější, pak jméno.
public func recogniseFrame(lines: [String]) -> (key: String?, strength: ScanStrength) {
    if let line = parseCollectorLine(lines.joined(separator: "\n")) {
        return ("line:\(line.set):\(line.number):\(line.lang ?? "")", .high)
    }
    guard let name = cardNameCandidates(lines).first else { return (nil, .low) }
    let folded = foldScanText(name)
    return folded.count >= 4 ? ("name:\(folded)", .medium) : (nil, .low)
}
