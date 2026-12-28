import Foundation

// Časovač hry: odpočet na každý tah, nebo na celou hru. Hodiny neběží nikde jinde než v datech:
// uložené je jen „od kdy“ a „kdy se zastavily“, zbytek se dopočítá z aktuálního času. Díky tomu
// ukazují všechny telefony u sdíleného stolu totéž a nic se kvůli tikání neposílá.
//
// Po vypršení se hra sama nepřepíná (hráč může mít kouzlo na zásobníku), jen se počítá přes čas.

public struct GameTimer: Hashable, Sendable {
    public enum Mode: String, CaseIterable, Sendable {
        /// Každý tah má svůj limit.
        case turn
        /// Jeden limit na celou hru.
        case game

        public var defaultSeconds: Int { self == .turn ? 3 * 60 : 90 * 60 }
        public var range: ClosedRange<Int> { self == .turn ? 30...(30 * 60) : (5 * 60)...(6 * 60 * 60) }
        public var step: Int { self == .turn ? 30 : 5 * 60 }
    }

    public var mode: Mode
    /// Limit v sekundách.
    public var seconds: Int
    /// Od kdy se odpočítává (posunuté o pauzy). Nil = hra ještě nezačala.
    public var since: String?
    /// Kdy se časovač zastavil (nil = běží).
    public var pausedAt: String?
    /// Kolik sekund spotřeboval předchozí tah: „Zpět“ po omylem ukončeném tahu mu je zase započítá.
    public var previousUsed: Double?

    public init(mode: Mode, seconds: Int? = nil) {
        self.mode = mode
        self.seconds = min(mode.range.upperBound, max(mode.range.lowerBound, seconds ?? mode.defaultSeconds))
    }

    public var isPaused: Bool { pausedAt != nil }

    /// Spotřebovaný čas; pauza se nepočítá.
    func used(at now: Date) -> TimeInterval {
        guard let start = since.flatMap(parseISODate) else { return 0 }
        return max(0, (pausedAt.flatMap(parseISODate) ?? now).timeIntervalSince(start))
    }

    /// Začne odpočítávat od začátku.
    mutating func start(at: String) {
        since = at
        pausedAt = nil
        previousUsed = nil
    }

    /// Nový tah: limit na tah začne znovu, zastavený časovač zůstane stát.
    mutating func nextTurn(at: String) {
        guard mode == .turn, since != nil else { return }
        previousUsed = parseISODate(at).map(used(at:))
        since = at
        if isPaused { pausedAt = at }
    }

    /// Zpět po konci tahu v čase `at`.
    mutating func undoTurn(endedAt at: String) {
        guard mode == .turn, let used = previousUsed, let end = parseISODate(at) else { return }
        since = isoString(end.addingTimeInterval(-used))
        previousUsed = nil
    }

    mutating func togglePause(at: String) {
        guard let start = since.flatMap(parseISODate), let now = parseISODate(at) else { return }
        if let paused = pausedAt.flatMap(parseISODate) {
            since = isoString(start.addingTimeInterval(max(0, now.timeIntervalSince(paused))))
            pausedAt = nil
        } else {
            pausedAt = at
        }
    }

    /// Stejné nastavení pro novou hru, hodiny ještě neběží.
    public var fresh: GameTimer { GameTimer(mode: mode, seconds: seconds) }
}

public extension LifeGame {
    /// Zapne, změní nebo vypne (nil) časovač. V rozehrané hře začne hned; změna limitu běžící čas nemaže.
    mutating func setTimer(_ mode: GameTimer.Mode?, seconds: Int? = nil, at: String) {
        guard let mode else {
            timer = nil
            return
        }
        var next = GameTimer(mode: mode, seconds: seconds)
        if let timer, timer.mode == mode {
            next.since = timer.since
            next.pausedAt = timer.pausedAt
            next.previousUsed = timer.previousUsed
        } else if activePlayer != nil {
            next.start(at: at)
        }
        timer = next
    }

    mutating func toggleTimerPause(at: String) {
        guard winner == nil else { return }
        timer?.togglePause(at: at)
    }

    /// Hráč je na tahu mimo pořadí; první volba začne počítat tahy.
    mutating func makeActive(_ playerId: String, at: String) {
        guard player(playerId) != nil else { return }
        guard activePlayer != nil else { return startTurns(with: playerId, at: at) }
        activePlayer = playerId
        turnStartedAt = at
        timer?.nextTurn(at: at)
        // Není to konec tahu, „Zpět“ se k předchozímu hráči nevrací.
        timer?.previousUsed = nil
    }

    /// Kolik sekund zbývá (záporné = přes čas). Nil = hra je bez časovače.
    /// Dohraná hra čas zastaví ve chvíli poslední změny.
    func timerRemaining(at now: Date) -> TimeInterval? {
        guard let timer else { return nil }
        let end = winner == nil ? now : history.first.flatMap { parseISODate($0.at) } ?? now
        return Double(timer.seconds) - timer.used(at: end)
    }

    /// Kdy čas vyprší. Nil, když časovač neběží.
    var timerDeadline: Date? {
        guard let timer, !timer.isPaused, winner == nil, let start = timer.since.flatMap(parseISODate) else { return nil }
        return start.addingTimeInterval(Double(timer.seconds))
    }
}

/// „2:05“, „1:15:00“, přes čas „+0:12“.
public func timerText(_ remaining: TimeInterval) -> String {
    let total = remaining >= 0 ? Int(remaining.rounded(.up)) : Int(-remaining)
    let sign = remaining < 0 ? "+" : ""
    let seconds = String(format: "%02d", total % 60)
    guard total >= 3600 else { return "\(sign)\(total / 60):\(seconds)" }
    return "\(sign)\(total / 3600):\(String(format: "%02d", total / 60 % 60)):\(seconds)"
}

// MARK: - Uložení

extension GameTimer {
    init?(json value: JSONValue) {
        guard let mode = value["mode"]?.stringValue.flatMap(Mode.init(rawValue:)),
              let seconds = value["seconds"]?.numberValue, seconds.isFinite, abs(seconds) < 1e9 else { return nil }
        self.init(mode: mode, seconds: Int(seconds))
        since = value["since"]?.stringValue
        pausedAt = value["pausedAt"]?.stringValue
        previousUsed = value["previousUsed"]?.numberValue
    }

    var json: JSONValue {
        var object: [String: JSONValue] = ["mode": .string(mode.rawValue), "seconds": .number(Double(seconds))]
        if let since { object["since"] = .string(since) }
        if let pausedAt { object["pausedAt"] = .string(pausedAt) }
        if let previousUsed { object["previousUsed"] = .number(previousUsed) }
        return .object(object)
    }
}
