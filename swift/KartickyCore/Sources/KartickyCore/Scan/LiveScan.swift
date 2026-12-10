import Foundation

// Skenování bez focení (port liveScan.ts): kamera čte kartu několikrát za vteřinu a karta je
// „přečtená“, když se stejná karta pozná ve víc snímcích za sebou (2 snímky s řádkem se
// sběratelským číslem, 3 podle jména). Po přečtení je skener zamčený: dokud je v rámečku karta
// (jakýkoli přečtený text nebo obdélník karty), nic dalšího se nepřečte, ani když OCR chvíli
// nic nevidí nebo přeskakuje mezi jménem a sběratelským číslem. Odemkne se, až je rámeček
// `liveScanGoneSeconds` úplně prázdný; pak jde přiložit další kartu (i druhý kus stejné).

public enum ScanStrength: String, Sendable { case high, medium, low }

public struct LiveScanState: Sendable, Hashable {
    public var candidate: String?
    public var hits = 0
    /// Přečtená karta; dokud není `nil`, skener čeká, až karta z rámečku zmizí.
    public var accepted: String?
    /// Kdy byla karta v rámečku naposledy vidět.
    public var lastSeen: TimeInterval = 0

    public init() {}

    /// Karta je přečtená a čeká se, až ji uživatel z rámečku vyndá.
    public var waitingForRemoval: Bool { accepted != nil }
}

/// Tak dlouho musí být rámeček prázdný, aby šla přečíst další karta (i další kus stejné).
public let liveScanGoneSeconds: TimeInterval = 1.5

/// Dva klíče snímků jsou stejná karta: stejný řádek, nebo skoro stejné jméno (OCR kolísá o písmeno).
public func sameLiveKey(_ lhs: String?, _ rhs: String?) -> Bool {
    guard let lhs, let rhs else { return false }
    if lhs == rhs { return true }
    guard lhs.hasPrefix("name:"), rhs.hasPrefix("name:") else { return false }
    return nameSimilarity(String(lhs.dropFirst(5)), String(rhs.dropFirst(5))) >= 0.8
}

/// Jeden snímek kamery. `cardInFrame`: kamera vidí obdélník karty (i když text nejde přečíst).
public func liveStep(
    _ state: LiveScanState, key: String?, strength: ScanStrength, now: TimeInterval, cardInFrame: Bool = false
) -> (state: LiveScanState, accept: Bool) {
    var next = state
    let readable = key != nil && strength != .low
    if state.accepted != nil {
        // Zamčeno po přečtení: cokoli v rámečku znamená, že karta pořád leží.
        if readable || cardInFrame {
            next.lastSeen = now
        } else if now - state.lastSeen >= liveScanGoneSeconds {
            next.accepted = nil
        }
        next.candidate = nil
        next.hits = 0
        return (next, false)
    }
    guard let key, readable else {
        next.candidate = nil
        next.hits = 0
        return (next, false)
    }
    next.hits = sameLiveKey(key, state.candidate) ? state.hits + 1 : 1
    next.candidate = key
    next.lastSeen = now
    let accept = next.hits >= (strength == .high ? 2 : 3)
    if accept {
        next.accepted = key
        next.candidate = nil
        next.hits = 0
    }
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
