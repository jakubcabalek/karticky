import Foundation

// Film hry: z průběhu dohrané hry (počítadlo životů) se složí krátké video. Tady je jen to, co jde
// otestovat: celý průběh (`GameLog`), křivky životů, důležité momenty a časování filmu.
// Kreslení a video jsou v aplikaci (`Screens/Game/Film`).

/// Celý průběh hry. Hra sama drží jen posledních `LifeGame.historyLength` změn (posílá se celá mezi
/// telefony u sdíleného stolu), starší změny si každý telefon schovává tady.
public struct GameLog: Codable, Hashable, Sendable {
    public var game: LifeGame
    /// Změny, které už z historie hry vypadly, od nejstarší.
    public var earlier: [LifeChange]

    public init(game: LifeGame, earlier: [LifeChange] = []) {
        self.game = game
        self.earlier = earlier
    }

    /// Všechny známé změny od nejstarší.
    public var changes: [LifeChange] { earlier + game.history.reversed() }

    /// Hra se změnila: schová změny, které vypadly z konce plné historie. Nová hra začíná s prázdným průběhem.
    /// Změny vzaté zpět (Zpět) mizí z plné ani neplné historie zepředu, takže se neschovají.
    public mutating func update(to next: LifeGame) {
        defer { game = next }
        guard next.startedAt == game.startedAt else {
            earlier = []
            return
        }
        let old = game.history
        let known = Set(old)
        let added = next.history.prefix { !known.contains($0) }.count
        guard old.count + max(1, added) > LifeGame.historyLength else { return }
        let kept = Set(next.history)
        let lastKept = old.lastIndex { kept.contains($0) } ?? -1
        earlier += old[(lastKept + 1)...].reversed()
    }
}

/// Důležitý moment hry, u kterého se film zastaví.
public struct FilmMoment: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        /// Vítěz měl nejmíň životů a prohrával.
        case low
        /// Od téhle chvíle vítěz vedl až do konce.
        case lead
        /// Největší ztráta životů najednou.
        case hit
        /// Hráč vypadl.
        case out
    }

    public var kind: Kind
    public var playerId: String
    /// Kdo zranění dal (víme jen u commander damage).
    public var from: String?
    /// Počet životů: u `low` kolik jich zbylo, u `hit` kolik jich ubylo.
    public var amount: Int
    /// Proč hráč vypadl (`LifeGame.defeat`).
    public var reason: String?
    public var turn: Int?
    /// Kdy se to stalo, 0…1 osy filmu.
    public var time: Double

    public var id: String { "\(kind.rawValue)-\(playerId)" }
}

/// Stav stolu v jednom okamžiku. Pole jsou ve stejném pořadí jako `GameFilm.players`.
public struct FilmPoint: Hashable, Sendable {
    public var time: Double
    public var turn: Int?
    public var life: [Int]
    public var out: [Bool]
}

public struct GameFilm: Hashable, Sendable {
    public var players: [LifePlayer]
    public var winner: LifePlayer
    public var format: String?
    public var startedAt: String
    /// Délka hry; nil u zapomenuté hry (víc než 12 hodin) nebo kratší než minuta.
    public var minutes: Int?
    /// Kolikátým tahem hra skončila (jen když se tahy počítaly).
    public var turns: Int?
    public var points: [FilmPoint]
    /// Od nejstaršího.
    public var moments: [FilmMoment]
    public var headline: String

    /// Pauza mezi změnami se ve filmu počítá nejvýš jako tolik sekund (večeře hru neroztáhne).
    static let longestPause: TimeInterval = 240
    /// Ťuknutí u jednoho hráče tak rychle po sobě jsou jedna rána.
    static let hitWindow: TimeInterval = 2.5

    /// Nil, dokud hra nemá vítěze nebo se v ní nezměnily životy, jed ani se nikdo nevzdal.
    public init?(_ log: GameLog) {
        let game = log.game
        guard let winner = game.winner else { return nil }
        let changes = log.changes
        guard changes.contains(where: { $0.what != "turn" }) else { return nil }

        // Začátek se dopočítá pozpátku ze známého konce: sedí, i když se telefon ke stolu připojil později.
        var state = game
        for change in changes.reversed() { state.apply(change, sign: -1) }
        let turnEnds = changes.filter { $0.what == "turn" }.count
        var turn: Int? = turnEnds > 0 ? max(1, (game.turn ?? turnEnds + 1) - turnEnds) : nil

        let seconds = Self.compressedTimes(changes, startedAt: game.startedAt)
        let total = max(seconds.last ?? 0, 1)
        var points = [FilmPoint(state, time: 0, turn: turn)]
        for (index, change) in changes.enumerated() {
            state.apply(change, sign: 1)
            if change.what == "turn" { turn = turn.map { $0 + 1 } }
            points.append(FilmPoint(state, time: seconds[index] / total, turn: turn))
        }

        let seat = game.players.firstIndex { $0.id == winner.id } ?? 0
        let story = Self.leadStory(points, winner: seat, startingLife: game.startingLife)
        var moments = Self.eliminations(game, changes: changes, points: points)
        if let hit = Self.biggestHit(changes, points: points) { moments.append(hit) }
        for (kind, index) in [(FilmMoment.Kind.low, story.low), (.lead, story.lead)] {
            guard let point = index.map({ points[$0] }) else { continue }
            moments.append(FilmMoment(kind: kind, playerId: winner.id, amount: point.life[seat], turn: point.turn, time: point.time))
        }

        players = game.players
        self.winner = winner
        format = game.format == .constructed ? nil : game.format?.label ?? (game.commander ? GameFormat.commander.label : nil)
        startedAt = game.startedAt
        minutes = Self.minutes(from: game.startedAt, to: changes.last?.at)
        turns = turn
        self.points = points
        // Stejný čas: nejdřív rána, až pak vyřazení, které způsobila.
        let order: [FilmMoment.Kind] = [.low, .hit, .lead, .out]
        self.moments = moments.sorted {
            $0.time != $1.time ? $0.time < $1.time
                : (order.firstIndex(of: $0.kind) ?? 0) < (order.firstIndex(of: $1.kind) ?? 0)
        }
        if let low = story.low {
            headline = "Obrat \(Self.fromLives(points[low].life[seat]))"
        } else if !story.wasBehind {
            headline = "Vedení od začátku do konce"
        } else if (1...5).contains(winner.life) {
            headline = "Výhra o poslední životy"
        } else {
            headline = "Vítězí \(winner.name)"
        }
    }

    public func seat(_ playerId: String) -> Int? { players.firstIndex { $0.id == playerId } }

    public func name(_ playerId: String) -> String { players.first { $0.id == playerId }?.name ?? "Hráč" }

    /// Stav stolu v čase osy (poslední známý bod).
    public func point(at time: Double) -> FilmPoint {
        points.last { $0.time <= time } ?? points[0]
    }

    public var lifeRange: ClosedRange<Int> {
        let all = points.flatMap(\.life)
        return min(0, all.min() ?? 0)...max(1, all.max() ?? 1)
    }

    /// Titulek momentu. Bez minulého času, ať sedí u každého jména.
    public func title(_ moment: FilmMoment) -> String {
        switch moment.kind {
        case .low: "\(name(moment.playerId)): \(czechPlural(moment.amount, "zbývá", "zbývají", "zbývá")) \(moment.amount) \(lifeWord(moment.amount))"
        case .lead: "\(name(moment.playerId)) jde do vedení"
        case .hit: "Největší rána: −\(moment.amount)"
        case .out: "\(name(moment.playerId)) vypadává"
        }
    }

    public func detail(_ moment: FilmMoment) -> String {
        let what: String? = switch moment.kind {
        case .low: "Zlom hry"
        case .lead: "A už ho nepustí"
        case .hit: moment.from.map { "\(name($0)) → \(name(moment.playerId))" } ?? name(moment.playerId)
        // Jméno za „od“ by chtělo skloňovat, proto jen tečka: „21 commander damage · Bára“.
        case .out: moment.reason?.replacingOccurrences(of: "commander damage od ", with: "commander damage · ")
        }
        return [what, moment.turn.map { "tah \($0)" }].compactMap(\.self).joined(separator: " · ")
    }
}

// MARK: - Rozbor

private extension GameFilm {
    static func compressedTimes(_ changes: [LifeChange], startedAt: String) -> [TimeInterval] {
        var last = parseISODate(startedAt)
        var elapsed: TimeInterval = 0
        return changes.map { change in
            if let at = parseISODate(change.at) {
                // Hodiny dvou telefonů se můžou lišit: čas nikdy nejde zpátky.
                if let last { elapsed += min(longestPause, max(0, at.timeIntervalSince(last))) }
                last = max(last ?? at, at)
            }
            return elapsed
        }
    }

    static func minutes(from start: String, to end: String?) -> Int? {
        guard let start = parseISODate(start), let end = end.flatMap(parseISODate) else { return nil }
        let minutes = Int(end.timeIntervalSince(start) / 60)
        return (1...720).contains(minutes) ? minutes : nil
    }

    /// Kdy vítěz prohrával nejvíc a odkdy vedl natrvalo (indexy do `points`).
    static func leadStory(_ points: [FilmPoint], winner: Int, startingLife: Int) -> (low: Int?, lead: Int?, wasBehind: Bool) {
        func margin(_ point: FilmPoint) -> Int? {
            let others = point.life.indices.filter { $0 != winner && !point.out[$0] }.map { point.life[$0] }
            return others.max().map { point.life[winner] - $0 }
        }
        let behind = points.indices.filter { (margin(points[$0]) ?? 1) < 0 }
        guard let last = behind.last else { return (nil, nil, false) }
        let lowest = behind.min { points[$0].life[winner] < points[$1].life[winner] }
        // Obrat = vítěz spadl na čtvrtinu životů nebo níž. Nula a míň je překlep, který někdo opravil.
        let low = lowest.flatMap { (1...max(1, startingLife / 4)).contains(points[$0].life[winner]) ? $0 : nil }
        // Vedení převzaté až vyřazením posledního soupeře není moment, to je konec hry.
        let lead = points.indices.dropFirst(last + 1).first { (margin(points[$0]) ?? 0) > 0 }
        return (low, lead, true)
    }

    /// Kdy kdo vypadl natrvalo (opravený překlep se nepočítá).
    static func eliminations(_ game: LifeGame, changes: [LifeChange], points: [FilmPoint]) -> [FilmMoment] {
        game.players.enumerated().compactMap { seat, player in
            guard let reason = game.defeat(player) else { return nil }
            let since = (points.lastIndex { !$0.out[seat] } ?? -1) + 1
            // Vyřazení bez záznamu v historii (hra ze starší verze) se ukáže na konci.
            let point = since < points.count ? points[since] : points[points.count - 1]
            return FilmMoment(kind: .out, playerId: player.id, amount: 0, reason: reason, turn: point.turn, time: point.time)
        }
    }

    static func biggestHit(_ changes: [LifeChange], points: [FilmPoint]) -> FilmMoment? {
        struct Hit { var change: LifeChange; var lost: Int; var at: Date?; var index: Int }
        var hits: [Hit] = []
        var open: [String: Int] = [:]
        for (index, change) in changes.enumerated() where change.what == "life" || change.what == "commander" {
            let key = "\(change.playerId)|\(change.what)|\(change.from ?? "")"
            let lost = change.what == "life" ? -change.delta : change.delta
            let at = parseISODate(change.at)
            if let current = open[key], let at, let last = hits[current].at, at.timeIntervalSince(last) <= hitWindow {
                hits[current].lost += lost
                hits[current].at = at
                hits[current].index = index
            } else {
                open[key] = hits.count
                hits.append(Hit(change: change, lost: lost, at: at, index: index))
            }
        }
        guard let best = hits.max(by: { $0.lost < $1.lost }), best.lost >= 2 else { return nil }
        let point = points[best.index + 1]
        let from = best.change.from.flatMap { $0.split(separator: ":").first.map(String.init) }
        return FilmMoment(kind: .hit, playerId: best.change.playerId, from: from, amount: best.lost, turn: point.turn, time: point.time)
    }

    /// „z 5 životů“, „ze 4 životů“, „z 1 života“ (podle výslovnosti číslovky).
    static func fromLives(_ count: Int) -> String {
        let first = count >= 100 ? 1 : count < 20 ? count : count / 10
        let voiced = count < 20 ? [2, 3, 4, 6, 7, 12, 13, 14, 16, 17].contains(count) : [2, 3, 4, 6, 7].contains(first)
        return "\(voiced ? "ze" : "z") \(count) \(count == 1 ? "života" : "životů")"
    }
}

private extension FilmPoint {
    init(_ game: LifeGame, time: Double, turn: Int?) {
        self.init(time: time, turn: turn, life: game.players.map(\.life), out: game.players.map { game.defeat($0) != nil })
    }
}

private extension LifeGame {
    /// Změna z historie dopředu (`sign` 1) nebo pozpátku (−1), bez zápisu do historie.
    mutating func apply(_ change: LifeChange, sign: Int) {
        guard let index = players.firstIndex(where: { $0.id == change.playerId }) else { return }
        let delta = change.delta * sign
        switch change.what {
        case "turn": break
        case "life": players[index].life += delta
        case LifeChange.concede: players[index].conceded = delta > 0
        case "commander", "commanderInfect":
            if change.what == "commander" {
                players[index].life -= delta
            } else {
                players[index].counters[CounterKind.poison.rawValue, default: 0] += delta
            }
            if let from = change.from { players[index].commanderDamage[from, default: 0] += delta }
        default: players[index].counters[change.what, default: 0] += delta
        }
    }
}

// MARK: - Časování

/// Kdy se ve filmu co ukazuje: úvod s hráči, křivky životů se zastávkami u momentů, závěr s vítězem.
public struct FilmScript: Hashable, Sendable {
    public enum Scene: Hashable, Sendable {
        /// `progress` 0…1 v rámci scény.
        case intro(progress: Double)
        /// `time` je místo na ose hry, `moment` index momentu, u kterého film zrovna stojí.
        case race(time: Double, moment: Int?, progress: Double)
        case finale(progress: Double)
    }

    public static let intro = 2.6
    public static let run = 6.0
    public static let finale = 4.4

    private let stops: [Double]
    /// Jak dlouho film stojí u jednoho momentu; u mnoha momentů kratší, ať film není dlouhý.
    public let hold: Double

    public init(_ film: GameFilm) {
        stops = film.moments.map(\.time)
        hold = min(1.3, 7.2 / Double(max(1, stops.count)))
    }

    public var duration: Double { Self.intro + Self.run + hold * Double(stops.count) + Self.finale }

    /// Podíl scény, po kterém už se v ní nic nehýbe (náběh hráčů, popisku a závěru).
    public static let introMotion = 0.85, captionMotion = 0.2, finaleMotion = 0.16

    /// Scéna, ve které se dojetý pohyb už nemění: stejná hodnota = stejný obraz, video ho nekreslí znovu.
    public func settledScene(at seconds: Double) -> Scene {
        switch scene(at: seconds) {
        case let .intro(progress): .intro(progress: min(progress, Self.introMotion))
        case let .race(time, moment, progress): .race(time: time, moment: moment, progress: min(progress, Self.captionMotion))
        case let .finale(progress): .finale(progress: min(progress, Self.finaleMotion))
        }
    }

    public func scene(at seconds: Double) -> Scene {
        var left = max(0, seconds)
        if left < Self.intro { return .intro(progress: left / Self.intro) }
        left -= Self.intro
        var from = 0.0
        for (index, stop) in stops.enumerated() {
            let travel = (stop - from) * Self.run
            if left < travel { return .race(time: from + left / Self.run, moment: nil, progress: 0) }
            left -= travel
            if left < hold { return .race(time: stop, moment: index, progress: left / hold) }
            left -= hold
            from = stop
        }
        let rest = (1 - from) * Self.run
        if left < rest { return .race(time: from + left / Self.run, moment: nil, progress: 0) }
        return .finale(progress: min(1, (left - rest) / Self.finale))
    }
}
