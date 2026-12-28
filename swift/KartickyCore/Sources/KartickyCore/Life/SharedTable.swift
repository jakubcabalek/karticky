import Foundation

// Sdílené počítadlo: víc telefonů u jednoho stolu ukazuje stejnou hru. Jeden telefon stůl založí
// (hostitel) a drží platnou verzi hry, ostatní se k němu připojí (hosté). Spojení samo (Bluetooth,
// Wi-Fi) je v aplikaci; tady je jen to, co jde otestovat: zprávy a slučování změn.
//
// Host změní hru u sebe hned (nečeká na síť) a pošle hostiteli „co bylo“ a „co je“. Hostitel
// změnu přenese na svoji aktuální hru: počty (životy, žetony, commander damage) se sčítají,
// takže dvě ťuknutí na dvou telefonech ve stejnou chvíli se obě započítají, ostatní pole
// (jméno, velitel, monarcha, kdo je na tahu …) se přepíší jen tehdy, když je změna opravdu změnila.

/// Změna hry z telefonu hosta. `seq` roste o 1 u každé změny z jednoho telefonu.
public struct TableEdit: Codable, Hashable, Sendable {
    public var seq: Int
    public var base: LifeGame
    public var game: LifeGame

    public init(seq: Int, base: LifeGame, game: LifeGame) {
        self.seq = seq
        self.base = base
        self.game = game
    }
}

/// Platná hra u hostitele. `applied` = poslední započítaná změna od každého hosta (podle id telefonu).
public struct TableState: Codable, Hashable, Sendable {
    public var revision: Int
    public var game: LifeGame
    public var applied: [String: Int]

    public init(revision: Int, game: LifeGame, applied: [String: Int] = [:]) {
        self.revision = revision
        self.game = game
        self.applied = applied
    }
}

/// Zpráva mezi telefony u stolu.
public enum TableMessage: Codable, Hashable, Sendable {
    /// Hostitel → hosté: platná hra.
    case state(TableState)
    /// Host → hostitel: změna.
    case edit(TableEdit)
    /// Hostitel → hosté, jednou za `TableTiming.keepAlive`: „pořád tu jsem, platná verze je N“.
    /// Pár bajtů; drží spojení při životě a host podle něj pozná, že mu nějaký stav utekl.
    case ping(revision: Int)
    /// Host → hostitel: pošli mi celou platnou hru (něco mi uteklo).
    case resync

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    public static func decode(_ data: Data) -> TableMessage? { try? JSONDecoder().decode(TableMessage.self, from: data) }
}

// MARK: - Udržení spojení

/// Jak často a jak dlouho: málo zpráv kvůli baterce, ale výpadek se pozná do minuty.
public enum TableTiming {
    /// Hostitel pošle ping, když se mezitím nic jiného neposlalo.
    public static let keepAlive: Duration = .seconds(20)
    /// Host od hostitele tak dlouho nic neslyšel: spojení je mrtvé, i když tvrdí opak.
    public static let silenceLimit: TimeInterval = 65

    /// Pauza před dalším pokusem o připojení: 1, 2, 4, 8, pak po 15 s (ať se rádio nezahltí).
    public static func reconnectDelay(attempt: Int) -> Duration {
        .seconds(min(15, 1 << min(max(0, attempt), 4)))
    }

    /// Po kolika neúspěšných pokusech se hledání a spojení založí znovu od začátku
    /// (MultipeerConnectivity občas uvízne a stejného hostitele už znovu „nenajde“).
    public static let freshStartEvery = 3
}

// MARK: - Slučování

public extension LifeGame {
    /// Přenese změnu `base` → `edited` na tuhle (aktuální) hru.
    ///
    /// - Nová hra nebo jiní hráči v `edited` vyhrají celí (Nová hra, Znovu od začátku).
    /// - Změna z jiné hry, než která teď běží, se zahodí.
    /// - Životy, žetony a commander damage se přičtou jako rozdíl.
    /// - Ostatní pole se přepíšou, jen když je změna změnila.
    /// - Historie: nové záznamy ze změny navrch, záznamy, které změna vzala zpět (Zpět), zmizí.
    func merging(_ edited: LifeGame, from base: LifeGame) -> LifeGame {
        if edited.startedAt != base.startedAt || edited.players.map(\.id) != base.players.map(\.id) { return edited }
        guard startedAt == base.startedAt, players.map(\.id) == base.players.map(\.id) else { return self }
        if edited == base { return self }

        var result = self
        result.startingLife = pick(base.startingLife, edited.startingLife, startingLife)
        result.commander = pick(base.commander, edited.commander, commander)
        result.format = pick(base.format, edited.format, format)
        result.monarch = pick(base.monarch, edited.monarch, monarch)
        result.initiative = pick(base.initiative, edited.initiative, initiative)
        result.dayNight = pick(base.dayNight, edited.dayNight, dayNight)
        result.firstPlayer = pick(base.firstPlayer, edited.firstPlayer, firstPlayer)
        result.odds = pick(base.odds, edited.odds, odds)
        result.timer = mergedTimer(edited, from: base)
        // Tah se bere jako celek (kdo, kolikátý, od kdy): dvakrát „Konec tahu“ zároveň = jeden konec tahu.
        if base.activePlayer != edited.activePlayer || base.turn != edited.turn || base.turnStartedAt != edited.turnStartedAt {
            result.activePlayer = edited.activePlayer
            result.turn = edited.turn
            result.turnStartedAt = edited.turnStartedAt
        }
        for index in result.players.indices {
            result.players[index] = result.players[index].merging(edited.players[index], from: base.players[index])
        }
        result.history = mergedHistory(base: base.history, edited: edited.history, current: history)
        return result
    }

    /// Nastavení a pauza ze změny. Když mezitím někdo jiný ukončil tah a změna ne, hodiny nového
    /// tahu zůstanou (jinak by je pauza z druhého telefonu vrátila na začátek minulého tahu).
    private func mergedTimer(_ edited: LifeGame, from base: LifeGame) -> GameTimer? {
        guard edited.timer != base.timer else { return timer }
        guard let timer, var result = edited.timer, result.mode == timer.mode,
              turnStartedAt != base.turnStartedAt, edited.turnStartedAt == base.turnStartedAt,
              timer.mode == .turn else { return edited.timer }
        result.since = timer.since
        result.previousUsed = timer.previousUsed
        // Pauza zmáčknutá ještě před koncem tahu: nový tah stojí od svého začátku.
        if let paused = result.pausedAt, let since = timer.since, paused < since { result.pausedAt = since }
        return result
    }
}

private extension LifePlayer {
    func merging(_ edited: LifePlayer, from base: LifePlayer) -> LifePlayer {
        guard edited != base else { return self }
        var result = self
        result.life += edited.life - base.life
        result.counters = mergedCounts(base: base.counters, edited: edited.counters, current: counters)
        result.commanderDamage = mergedCounts(base: base.commanderDamage, edited: edited.commanderDamage, current: commanderDamage)
        result.name = pick(base.name, edited.name, name)
        result.color = pick(base.color, edited.color, color)
        result.conceded = pick(base.conceded, edited.conceded, conceded)
        result.partner = pick(base.partner, edited.partner, partner)
        result.profileId = pick(base.profileId, edited.profileId, profileId)
        result.deck = pick(base.deck, edited.deck, deck)
        result.commanderName = pick(base.commanderName, edited.commanderName, commanderName)
        result.commanderImage = pick(base.commanderImage, edited.commanderImage, commanderImage)
        result.infect = pick(base.infect, edited.infect, infect)
        return result
    }
}

/// Hodnota ze změny, pokud ji změna změnila, jinak aktuální.
private func pick<Value: Equatable>(_ base: Value, _ edited: Value, _ current: Value) -> Value {
    edited != base ? edited : current
}

/// Počty po klíčích: aktuální + rozdíl ze změny. Jed a žetony nejdou pod nulu, stejně jako při ťuknutí.
private func mergedCounts(base: [String: Int], edited: [String: Int], current: [String: Int]) -> [String: Int] {
    var result = current
    for key in Set(base.keys).union(edited.keys) {
        let delta = (edited[key] ?? 0) - (base[key] ?? 0)
        guard delta != 0 else { continue }
        result[key] = max(0, (result[key] ?? 0) + delta)
    }
    return result
}

private func mergedHistory(base: [LifeChange], edited: [LifeChange], current: [LifeChange]) -> [LifeChange] {
    // Záznamy přibývají navrch: nové jsou ty před prvním záznamem, který změna převzala ze základu.
    let kept = Set(base)
    let added = edited.prefix { !kept.contains($0) }
    let removed = Set(base).subtracting(edited)
    let merged = Array(added) + current.filter { !removed.contains($0) }
    return Array(merged.prefix(LifeGame.historyLength))
}

// MARK: - Hostitel

/// Telefon, který stůl založil: drží platnou hru a rozesílá ji.
public struct TableHost: Sendable, Equatable {
    public private(set) var state: TableState

    public init(game: LifeGame) {
        state = TableState(revision: 0, game: game)
    }

    public var game: LifeGame { state.game }

    /// Změna přímo na hostiteli. Vrátí stav k rozeslání.
    public mutating func change(to game: LifeGame) -> TableState? {
        guard game != state.game else { return nil }
        state.game = game
        state.revision += 1
        return state
    }

    /// Změna od hosta. Stejná nebo starší změna (poslaná znovu po výpadku spojení) se nezapočítá dvakrát.
    public mutating func receive(_ edit: TableEdit, from peer: String) -> TableState {
        guard edit.seq > state.applied[peer] ?? 0 else { return state }
        state.applied[peer] = edit.seq
        state.game = state.game.merging(edit.game, from: edit.base)
        state.revision += 1
        return state
    }
}

// MARK: - Host

/// Telefon připojený ke stolu: ukazuje hru od hostitele plus svoje změny, které hostitel ještě nepotvrdil.
public struct TableGuest: Sendable, Equatable {
    public let me: String
    public private(set) var confirmed: TableState?
    public private(set) var pending: [TableEdit] = []
    private var nextSeq = 1

    public init(me: String) {
        self.me = me
    }

    /// Co se má ukázat: hra od hostitele a navrch nepotvrzené změny. Nil = od hostitele zatím nic nepřišlo
    /// (telefon ukazuje svoji hru, ve které už nepotvrzené změny jsou).
    public var display: LifeGame? {
        guard let confirmed else { return nil }
        return pending.reduce(confirmed.game) { $0.merging($1.game, from: $1.base) }
    }

    /// Změna na tomhle telefonu. Vrátí zprávu pro hostitele.
    public mutating func change(from base: LifeGame, to game: LifeGame) -> TableEdit? {
        guard game != base else { return nil }
        let edit = TableEdit(seq: nextSeq, base: base, game: game)
        nextSeq += 1
        pending.append(edit)
        return edit
    }

    /// Hra od hostitele. Starší stav (zpráva dorazila pozdě) se zahodí; vrátí, jestli se něco změnilo.
    @discardableResult
    public mutating func receive(_ state: TableState) -> Bool {
        if let confirmed, state.revision < confirmed.revision, state.game.startedAt == confirmed.game.startedAt { return false }
        confirmed = state
        let done = state.applied[me] ?? 0
        pending.removeAll { $0.seq <= done }
        return true
    }

    /// Nové spojení s hostitelem (i po výpadku): jeho další stav se vezme, ať má jakékoli číslo verze.
    public mutating func reconnected() {
        confirmed = nil
    }

    /// Hostitel hlásí verzi `revision`: chybí tomuhle telefonu nějaký stav?
    public func needsResync(hostRevision: Int) -> Bool {
        guard let confirmed else { return true }
        return confirmed.revision < hostRevision
    }

    /// Po novém připojení: změny, které hostitel ještě nemá, se pošlou znovu.
    public var unsent: [TableEdit] { pending }
}
