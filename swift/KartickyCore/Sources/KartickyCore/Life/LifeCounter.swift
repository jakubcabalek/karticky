import Foundation

// Počítadlo životů ke stolu (port lifeCounter.ts, rozšířený). Stejný JSON jako hra uložená
// Expo aplikací (`karticky-life-game-v1`); nová pole jsou volitelná, TypeScript je nezná.
//
// Pravidla MTG (Comprehensive Rules), podle kterých počítadlo hlídá prohru:
// - 704.5a: hráč s 0 nebo méně životy prohrává (životy mohou jít do minusu, ukazují se).
// - 704.5c: 10 a více jedů (poison counters) = prohra.
// - 903.10a: 21 a více bojového zranění od jednoho a téhož velitele = prohra. Partneři se počítají
//   každý zvlášť. Commander damage je zranění, takže zároveň ubírá životy.
// - 903.8: daň za velitele, {2} navíc za každé předchozí seslání z command zóny (každý partner zvlášť).
// - 903.12: Brawl má daň za velitele, ale ne pravidlo 21 zranění od velitele; začíná se na 25 životech
//   ve dvou hráčích a na 30 ve více hráčích.
// - 104.3a: hráč se může kdykoli vzdát.

/// Barva panelu hráče.
public enum PlayerColor: String, CaseIterable, Codable, Sendable {
    case white, blue, black, red, green, gold
}

/// Výchozí barvy hráčů v pořadí míst u stolu.
public let playerColorOrder: [PlayerColor] = [.blue, .red, .green, .black, .white, .gold]

/// Žetony hráče (player counters) a pomocná počítadla.
public enum CounterKind: String, CaseIterable, Sendable {
    case poison, energy, experience, rad, storm, commanderCasts, partnerCasts

    public var label: String {
        switch self {
        case .poison: "Jed"
        case .energy: "Energie"
        case .experience: "Zkušenosti"
        case .rad: "Radiace"
        case .storm: "Storm"
        case .commanderCasts: "Daň za velitele"
        case .partnerCasts: "Daň za partnera"
        }
    }

    public var hint: String {
        switch self {
        case .poison: "Infect a toxic. 10 jedů = prohra."
        case .energy: "Platíš jí schopnosti s {E}."
        case .experience: "Experience counters, posilují některé velitele."
        case .rad: "Na začátku hlavní fáze mleješ tolik karet, kolik máš radiace; za každou mletou nezemi ztratíš 1 život a 1 radiaci."
        case .storm: "Kolik kouzel bylo v tomto tahu sesláno před kouzlem se storm."
        case .commanderCasts: "Kolikrát jsi velitele seslal z command zóny. Každé další seslání stojí o {2} víc."
        case .partnerCasts: "Totéž pro druhého velitele (partner, background …), počítá se zvlášť."
        }
    }

    /// Skutečné žetony na hráči (pravidlo 122). Storm a daň jsou jen pomůcky ke stolu.
    public var isPlayerCounter: Bool { self == .poison || self == .energy || self == .experience || self == .rad }
}

/// Formát hry: určuje počáteční životy a která pravidla se hlídají.
public enum GameFormat: String, CaseIterable, Sendable {
    case commander, brawl, constructed

    public var label: String {
        switch self {
        case .commander: "Commander"
        case .brawl: "Brawl"
        case .constructed: "Standard, Modern, Limited …"
        }
    }

    /// Počáteční životy podle oficiálních pravidel: Commander 40 (903.7), Brawl 25 ve dvou
    /// a 30 ve více hráčích (903.12), ostatní 20 (103.4).
    public func startingLife(players: Int) -> Int {
        switch self {
        case .commander: 40
        case .brawl: players > 2 ? 30 : 25
        case .constructed: 20
        }
    }

    /// Pravidlo 21 zranění od jednoho velitele (Brawl ho nemá).
    public var commanderDamage: Bool { self == .commander }
    public var commanderTax: Bool { self != .constructed }
}

/// Den a noc (pravidlo 730). Jakmile je jednou den nebo noc, hra už nikdy není „ani jedno“.
public enum DayNight: String, Codable, Sendable {
    case day, night
}

public struct LifePlayer: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var color: PlayerColor
    public var life: Int
    /// Podle `CounterKind.rawValue`; neznámé klíče z novějších verzí se zachovají.
    public var counters: [String: Int]
    /// Zranění od velitelů podle klíče zdroje (`commanderSource`).
    public var commanderDamage: [String: Int]
    public var conceded: Bool
    /// Hráč má dva velitele (partner, background, „Friends forever“ …).
    public var partner: Bool
    /// Kdo u panelu sedí: id hráče s aplikací (`PlayerProfile.id`), nil = host. Pro statistiky.
    public var profileId: String?
    /// Balíček, se kterým hraje. Pro statistiky.
    public var deck: MatchDeck?
    /// Velitel hráče: jméno a obrázek (Scryfall), panel ho má jako pozadí.
    public var commanderName: String?
    public var commanderImage: String?
    /// Velitel hráče má infect (702.90): jeho zranění hráčům dává jed místo ubírání životů,
    /// commander damage se počítá dál (21 = prohra platí i tak).
    public var infect: Bool = false

    /// Výřez ilustrace velitele: Scryfall má `art_crop` na stejné adrese jako `normal`.
    public var commanderArtURL: URL? {
        guard let commanderImage else { return nil }
        return URL(string: commanderImage.replacingOccurrences(of: "/normal/", with: "/art_crop/")
            .replacingOccurrences(of: "/large/", with: "/art_crop/")
            .replacingOccurrences(of: "/small/", with: "/art_crop/"))
    }

    public func counter(_ kind: CounterKind) -> Int { counters[kind.rawValue] ?? 0 }

    /// Zranění od jednoho velitele (`partner: true` = jeho druhý velitel).
    public func damage(from playerId: String, partner: Bool = false) -> Int {
        commanderDamage[commanderSource(playerId, partner: partner)] ?? 0
    }

    /// Nejvíc zranění od jednoho velitele: to rozhoduje o prohře.
    public var maxCommanderDamage: Int { commanderDamage.values.max() ?? 0 }

    /// Kolik {generic} many navíc teď stojí velitel (903.8).
    public func commanderTax(partner: Bool = false) -> Int { 2 * counter(partner ? .partnerCasts : .commanderCasts) }
}

/// Klíč zdroje commander damage: id hráče, u druhého velitele `id:2` (Expo aplikace zná jen id).
public func commanderSource(_ playerId: String, partner: Bool = false) -> String {
    partner ? "\(playerId):2" : playerId
}

/// Jedna změna v historii, aby šla vidět a vrátit.
public struct LifeChange: Hashable, Sendable, Codable {
    /// Hráč se vzdal (`delta` 1) nebo se vrátil do hry (−1).
    static let concede = "concede"

    public var playerId: String
    /// `life`, `commander`, `commanderInfect`, `turn`, `concede` nebo `CounterKind.rawValue`.
    public var what: String
    /// U commander damage klíč zdroje.
    public var from: String?
    public var delta: Int
    public var at: String

    public init(playerId: String, what: String, from: String? = nil, delta: Int, at: String) {
        self.playerId = playerId
        self.what = what
        self.from = from
        self.delta = delta
        self.at = at
    }
}

public struct LifeGame: Hashable, Sendable {
    public static let lifePresets = [20, 25, 30, 40]
    public static let poisonToLose = 10
    public static let commanderDamageToLose = 21
    public static let maxPlayers = 6
    static let historyLength = 100

    public var startingLife: Int
    /// Hlídá se pravidlo 21 zranění od velitele.
    public var commander: Bool
    /// Formát, ze kterého hra vznikla (nil = hra z Expo aplikace nebo vlastní nastavení).
    public var format: GameFormat?
    public var players: [LifePlayer]
    public var startedAt: String
    /// Nejnovější změny první.
    public var history: [LifeChange]
    /// Id hráče, který je monarcha (na konci svého tahu si lízne kartu).
    public var monarch: String?
    /// Id hráče, který má iniciativu (Undercity).
    public var initiative: String?
    public var dayNight: DayNight?
    /// Kdo byl vylosován jako začínající.
    public var firstPlayer: String?
    /// Kdo je na tahu, kolikátý tah hry běží (každý tah každého hráče se počítá) a od kdy.
    public var activePlayer: String?
    public var turn: Int?
    public var turnStartedAt: String?
    /// Kurzy a tipy z obrazovky „Kdo dneska vyhraje?“ (nil = hra bez kurzů).
    public var odds: GameOdds?
    /// Časovač na tah nebo na celou hru (nil = bez časovače).
    public var timer: GameTimer?

    /// Daň za velitele má smysl v Commanderu i v Brawlu.
    public var showsCommanderTax: Bool { commander || format == .brawl }

    public func player(_ id: String) -> LifePlayer? { players.first { $0.id == id } }
}

// MARK: - Nová hra

public extension LifeGame {
    /// Nová hra. 40 životů znamená výchozí Commander, ale obojí jde nastavit volně.
    init(players count: Int, startingLife: Int, commander: Bool? = nil, format: GameFormat? = nil, names: [String] = [],
         colors: [PlayerColor] = [], now: String) {
        let count = min(Self.maxPlayers, max(1, count))
        let life = min(999, max(1, startingLife))
        self.init(
            startingLife: life, commander: commander ?? format?.commanderDamage ?? (life >= 40), format: format,
            players: (0..<count).map { index in
                let name = index < names.count ? names[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                return LifePlayer(
                    id: "p\(index + 1)", name: name.isEmpty ? "Hráč \(index + 1)" : name,
                    color: index < colors.count ? colors[index] : playerColorOrder[index % playerColorOrder.count],
                    life: life, counters: emptyCounters(), commanderDamage: [:], conceded: false, partner: false,
                    commanderName: nil, commanderImage: nil
                )
            },
            startedAt: now, history: []
        )
    }

    /// Nová hra ve formátu (Commander 40, Brawl 25 nebo 30, ostatní 20).
    init(players count: Int, format: GameFormat, names: [String] = [], colors: [PlayerColor] = [], now: String) {
        self.init(players: count, startingLife: format.startingLife(players: count), format: format, names: names, colors: colors, now: now)
    }

    /// Stejní hráči, jména, barvy a partneři, všechno ostatní od začátku.
    func restarted(now: String) -> LifeGame {
        var game = self
        game.startedAt = now
        game.history = []
        game.monarch = nil
        game.initiative = nil
        game.dayNight = nil
        game.firstPlayer = nil
        game.activePlayer = nil
        game.turn = nil
        game.turnStartedAt = nil
        game.odds = nil
        game.timer = timer?.fresh
        game.players = players.map { player in
            var player = player
            player.life = startingLife
            player.counters = emptyCounters()
            player.commanderDamage = [:]
            player.conceded = false
            return player
        }
        return game
    }
}

func emptyCounters() -> [String: Int] {
    ["poison": 0, "energy": 0, "experience": 0, "rad": 0, "storm": 0]
}

// MARK: - Změny

public extension LifeGame {
    private mutating func update(_ playerId: String, record entry: LifeChange?, _ change: (inout LifePlayer) -> Void) {
        guard let index = players.firstIndex(where: { $0.id == playerId }) else { return }
        change(&players[index])
        if let entry, entry.delta != 0 {
            history.insert(entry, at: 0)
            if history.count > Self.historyLength { history.removeLast(history.count - Self.historyLength) }
        }
    }

    mutating func changeLife(_ playerId: String, by delta: Int, at: String) {
        update(playerId, record: LifeChange(playerId: playerId, what: "life", delta: delta, at: at)) { $0.life += delta }
    }

    /// Žetony nikdy neklesnou pod nulu; změna, která nic neudělala, není v historii.
    mutating func changeCounter(_ playerId: String, _ kind: CounterKind, by delta: Int, at: String) {
        changeCounter(playerId, key: kind.rawValue, by: delta, at: at)
    }

    private mutating func changeCounter(_ playerId: String, key: String, by delta: Int, at: String) {
        guard let player = player(playerId) else { return }
        let current = player.counters[key] ?? 0
        let next = max(0, current + delta)
        update(playerId, record: LifeChange(playerId: playerId, what: key, delta: next - current, at: at)) { $0.counters[key] = next }
    }

    /// Commander damage je bojové zranění: počítá se zvlášť od každého velitele a zároveň ubírá
    /// životy (jako v každém počítadle), takže jedno ťuknutí udělá obojí. Velitel s infectem
    /// místo životů dává jed (záznam „commanderInfect“, ať ho jde vrátit stejně).
    /// Zdrojem může být i vlastní velitel hráče, když ho ovládá soupeř (903.10a: počítá se podle velitele).
    mutating func changeCommanderDamage(_ playerId: String, from source: String, by delta: Int, at: String) {
        let sourcePlayer = source.split(separator: ":").first.map(String.init) ?? source
        guard let player = player(playerId), let dealer = self.player(sourcePlayer) else { return }
        changeCommanderDamage(playerId, from: source, by: delta, infect: dealer.infect, at: at, current: player.commanderDamage[source] ?? 0)
    }

    private mutating func changeCommanderDamage(_ playerId: String, from source: String, by delta: Int, infect: Bool, at: String, current: Int) {
        let applied = max(0, current + delta) - current
        let what = infect ? "commanderInfect" : "commander"
        update(playerId, record: LifeChange(playerId: playerId, what: what, from: source, delta: applied, at: at)) {
            if infect {
                $0.counters[CounterKind.poison.rawValue] = max(0, ($0.counters[CounterKind.poison.rawValue] ?? 0) + applied)
            } else {
                $0.life -= applied
            }
            $0.commanderDamage[source] = current + applied
        }
    }

    mutating func setInfect(_ playerId: String, _ infect: Bool) {
        update(playerId, record: nil) { $0.infect = infect }
    }

    /// S časem `at` se změna zapíše do historie (jde vrátit a film hry ví, kdy hráč skončil).
    mutating func setConceded(_ playerId: String, _ conceded: Bool, at: String? = nil) {
        guard player(playerId)?.conceded != conceded else { return }
        let entry = at.map { LifeChange(playerId: playerId, what: LifeChange.concede, delta: conceded ? 1 : -1, at: $0) }
        update(playerId, record: entry) { $0.conceded = conceded }
    }

    mutating func setPartner(_ playerId: String, _ partner: Bool) {
        update(playerId, record: nil) { $0.partner = partner }
    }

    /// Kdo u panelu sedí a s jakým balíčkem hraje (pro statistiky). Hráč s aplikací může sedět
    /// jen u jednoho panelu: z jiného se odebere.
    mutating func assign(_ playerId: String, profileId: String?, deck: MatchDeck?) {
        // Kurzy platily pro jiný balíček nebo jiného hráče.
        if let current = player(playerId), current.deck?.key != deck?.key || current.profileId != profileId { odds = nil }
        if let profileId {
            for index in players.indices where players[index].id != playerId && players[index].profileId == profileId {
                players[index].profileId = nil
            }
        }
        update(playerId, record: nil) { player in
            player.profileId = profileId
            player.deck = deck
        }
    }

    /// Velitel na panelu hráče (nil = bez obrázku). Barva panelu se řídí jeho barvami.
    mutating func setCommander(_ playerId: String, name: String?, image: String?, color: PlayerColor?) {
        update(playerId, record: nil) { player in
            player.commanderName = name
            player.commanderImage = image
            if let color { player.color = color }
        }
    }

    mutating func rename(_ playerId: String, to name: String, color: PlayerColor? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        update(playerId, record: nil) { player in
            if !trimmed.isEmpty { player.name = trimmed }
            if let color { player.color = color }
        }
    }

    /// Monarcha je vždy nejvýš jeden; nový monarcha ho bere předchozímu (pravidlo 724).
    mutating func toggleMonarch(_ playerId: String) {
        guard player(playerId) != nil else { return }
        monarch = monarch == playerId ? nil : playerId
    }

    /// Iniciativu má vždy nejvýš jeden hráč (pravidlo 725).
    mutating func toggleInitiative(_ playerId: String) {
        guard player(playerId) != nil else { return }
        initiative = initiative == playerId ? nil : playerId
    }

    /// Den → noc → den. První ťuknutí udělá den (pravidlo 730: hra se pak už nevrátí k „ani jedno“).
    mutating func toggleDayNight() {
        dayNight = dayNight == .day ? .night : .day
    }

    /// Hra začíná: hráč je na tahu jako první (tah 1).
    mutating func startTurns(with playerId: String, at: String) {
        guard player(playerId) != nil else { return }
        firstPlayer = playerId
        activePlayer = playerId
        turn = 1
        turnStartedAt = at
        timer?.start(at: at)
    }

    /// Další hráč po směru hry, který ještě hraje.
    func nextPlayer(after playerId: String) -> LifePlayer? {
        guard let index = players.firstIndex(where: { $0.id == playerId }) else { return nil }
        for offset in 1...players.count {
            let candidate = players[(index + offset) % players.count]
            if defeat(candidate) == nil { return candidate }
        }
        return nil
    }

    /// Konec tahu: na tahu je další hráč ve hře. Storm počítá kouzla jen v tomto tahu, takže se
    /// všem vynuluje (pravidlo 702.40a). Jde vrátit přes Zpět.
    mutating func endTurn(at: String) {
        guard let active = activePlayer, let next = nextPlayer(after: active) else { return }
        let storms = players.filter { $0.counter(.storm) > 0 }
        for player in storms {
            update(player.id, record: nil) { $0.counters[CounterKind.storm.rawValue] = 0 }
        }
        update(active, record: LifeChange(playerId: active, what: "turn", from: next.id, delta: 1, at: at)) { _ in }
        activePlayer = next.id
        turn = (turn ?? 1) + 1
        turnStartedAt = at
        timer?.nextTurn(at: at)
    }

    /// Vrátí nejnovější změnu.
    mutating func undo() {
        guard let last = history.first else { return }
        if last.what == "turn" {
            history.removeFirst()
            activePlayer = last.playerId
            turn = max(1, (turn ?? 2) - 1)
            timer?.undoTurn(endedAt: last.at)
            return
        }
        if last.what == LifeChange.concede {
            history.removeFirst()
            setConceded(last.playerId, last.delta < 0)
            return
        }
        switch last.what {
        case "life": changeLife(last.playerId, by: -last.delta, at: last.at)
        case "commander", "commanderInfect":
            // Vrátí se tak, jak se to zapsalo (i když se mezitím přepnul infect).
            if let from = last.from, let player = player(last.playerId) {
                changeCommanderDamage(
                    last.playerId, from: from, by: -last.delta, infect: last.what == "commanderInfect", at: last.at,
                    current: player.commanderDamage[from] ?? 0
                )
            }
        default: changeCounter(last.playerId, key: last.what, by: -last.delta, at: last.at)
        }
        // Vrácení samo přidá záznam; ten i vrácený záznam zmizí.
        if let index = history.firstIndex(of: last) { history.removeSubrange(0...index) }
    }
}

// MARK: - Prohra a vítěz

public extension LifeGame {
    /// Proč hráč prohrál: vzdal se, životy, jed, nebo 21 zranění od jednoho velitele. Nil = hraje dál.
    func defeat(_ player: LifePlayer) -> String? {
        if player.conceded { return "Vzdal se" }
        if player.life <= 0 { return "Došly životy" }
        if player.counter(.poison) >= Self.poisonToLose { return "\(Self.poisonToLose) jedů" }
        guard commander else { return nil }
        for (source, damage) in player.commanderDamage.sorted(by: { $0.key < $1.key }) where damage >= Self.commanderDamageToLose {
            return "\(Self.commanderDamageToLose) commander damage od \(sourceName(source))"
        }
        return nil
    }

    /// Jméno velitele podle klíče zdroje: „Eva“, u druhého velitele „Eva (partner)“.
    func sourceName(_ source: String) -> String {
        let parts = source.split(separator: ":")
        let name = parts.first.flatMap { player(String($0))?.name } ?? "soupeře"
        return parts.count > 1 ? "\(name) (partner)" : name
    }

    /// Jediný hráč, který zůstal ve hře.
    var winner: LifePlayer? {
        guard players.count > 1 else { return nil }
        let standing = players.filter { defeat($0) == nil }
        return standing.count == 1 ? standing[0] : nil
    }

    /// Změny životů rychle po sobě se sečtou do jedné bubliny, např. „−3“.
    func recentDelta(_ playerId: String, now: Date, window: TimeInterval = 1.5) -> Int {
        var sum = 0
        var last = now
        for entry in history where entry.playerId == playerId && (entry.what == "life" || entry.what == "commander") {
            guard let at = parseISODate(entry.at), last.timeIntervalSince(at) <= window else { break }
            sum += entry.what == "commander" ? -entry.delta : entry.delta
            last = at
        }
        return sum
    }
}

// MARK: - Commander damage v panelu

/// Velitel, od kterého hráč dostává commander damage: hráč a jestli jde o jeho partnera.
public struct CommanderDamageSource: Hashable, Sendable, Identifiable {
    public let playerId: String
    public let partner: Bool
    public var key: String { commanderSource(playerId, partner: partner) }
    public var id: String { key }

    public init(playerId: String, partner: Bool = false) {
        self.playerId = playerId
        self.partner = partner
    }
}

public extension LifeGame {
    /// Stránky commander damage v panelu hráče (přejetí prstem nahoru a dolů): velitelé soupeřů
    /// po směru od hráče, partner hned za svým velitelem. Vlastní velitel jen tehdy, když už od něj
    /// hráč zranění má (ovládal ho soupeř); jinak se zadává v žetonech.
    func commanderDamageSources(for playerId: String) -> [CommanderDamageSource] {
        guard let seat = players.firstIndex(where: { $0.id == playerId }) else { return [] }
        let order = players[(seat + 1)...] + players[..<seat]
        var sources: [CommanderDamageSource] = []
        for source in order {
            sources.append(CommanderDamageSource(playerId: source.id))
            if source.partner { sources.append(CommanderDamageSource(playerId: source.id, partner: true)) }
        }
        let me = players[seat]
        for own in [CommanderDamageSource(playerId: playerId), CommanderDamageSource(playerId: playerId, partner: true)]
        where (me.commanderDamage[own.key] ?? 0) > 0 {
            sources.append(own)
        }
        return sources
    }

    /// Kolik commander damage hráč od koho dostal (jen nenulové), ve stejném pořadí jako stránky panelu.
    /// Zdroje, které už ve hře nejsou (partner vypnutý), zůstanou na konci, ať se nic neztratí.
    func commanderDamageReceived(by playerId: String) -> [(source: CommanderDamageSource, damage: Int)] {
        guard let player = player(playerId) else { return [] }
        var result = commanderDamageSources(for: playerId).compactMap { source -> (CommanderDamageSource, Int)? in
            let damage = player.commanderDamage[source.key] ?? 0
            return damage > 0 ? (source, damage) : nil
        }
        let shown = Set(result.map(\.0.key))
        for (key, damage) in player.commanderDamage.sorted(by: { $0.key < $1.key }) where damage > 0 && !shown.contains(key) {
            let parts = key.split(separator: ":")
            result.append((CommanderDamageSource(playerId: String(parts[0]), partner: parts.count > 1), damage))
        }
        return result.map { (source: $0.0, damage: $0.1) }
    }

    /// Kolik commander damage velitel (nebo partner) hráče rozdal všem dohromady.
    func commanderDamageDealt(by source: CommanderDamageSource) -> Int {
        players.reduce(0) { $0 + ($1.commanderDamage[source.key] ?? 0) }
    }
}

// MARK: - Popis změny

public extension LifeGame {
    /// Změna lidskou řečí pro historii: „Kuba −3 životy“, „Eva +1 Jed“, „Kuba 5 commander damage od Evy“.
    func describe(_ change: LifeChange) -> String {
        let who = player(change.playerId)?.name ?? "Hráč"
        let amount = change.delta > 0 ? "+\(change.delta)" : "−\(-change.delta)"
        switch change.what {
        case "life": return "\(who) \(amount) \(lifeWord(abs(change.delta)))"
        case "commander": return "\(who) \(amount) commander damage od \(change.from.map(sourceName) ?? "soupeře")"
        case "commanderInfect":
            return "\(who) \(amount) commander damage (infect, jed) od \(change.from.map(sourceName) ?? "soupeře")"
        case "turn": return "\(who) ukončil tah"
        case LifeChange.concede: return change.delta > 0 ? "\(who): vzdal se" : "\(who) je zpět ve hře"
        default: return "\(who) \(amount) \(CounterKind(rawValue: change.what)?.label ?? change.what)"
        }
    }
}

/// „1 život“, „3 životy“, „5 životů“.
public func lifeWord(_ count: Int) -> String {
    czechPlural(abs(count), "život", "životy", "životů")
}
