import Foundation

// Herní engine: jedna hra Commanderu pro 2–4 hráče od zamíchání po posledního hráče u stolu.
// Všechny hráče hraje stejná AI (`EngineAI*.swift`). Je to deterministický kód bez sítě:
// stejné semínko = stejná hra.
//
// Co engine hraje podle pravidel: tahy a fáze, jedna země za tah, mana ze zemí a zdrojů (barvy),
// zóna velitele s daní {2}, zásobník (kouzlo → odpovědi protikouzly → vyhodnocení od posledního),
// spouštěné schopnosti přes zásobník, boj (útočníci na hráče, blokování, first strike, double strike,
// trample, deathtouch, lifelink, flying/reach, menace, vigilance, haste, defender, indestructible),
// stavové akce (0 životů, 10 jedu, 21 zranění od velitele, lízání z prázdné knihovny), žetony,
// +1/+1 žetony, aury a vybavení, monarchu.
// Co zjednodušuje: cíle se vybírají až při vyhodnocení, priorita se předává jen kvůli protikouzlům,
// planeswalkery nejde napadnout, karty, kterým engine nerozumí, hrají jen jako tělo (viz `EngineSupport`).

final class EngineGame {
    var cards: [EngineCard]
    var players: [EnginePlayer]
    var battlefield: [Permanent] = []
    var stack: [StackItem] = []
    var nextId = 1
    var active = 0
    var monarch: Int?
    var finished = false
    var winner: Int?
    var comboWin = false
    /// Karty, které se vrátí na bojiště na začátku dalšího end stepu (Avacyn, Angel of Horror).
    var delayedReturns: [DelayedReturn] = []
    /// Fog: tenhle tah se bojové zranění neudělí.
    var fogged = false
    /// Je na bojišti aura nebo vybavení, které mění vrstvy hostitele (Lignify, Imprisoned in the Moon)?
    var layeredHosts = false
    /// Je na bojišti karta s omezením boje (`CombatRule`)? Bez ní se omezení vůbec nehledají.
    var combatRuleHosts = false
    /// Odstranění v reakci na útok míří jen na útočníky na tohoto hráče (`EngineInstantSpeed`).
    var removalFocus: Int?
    /// Bojový trik míří na tuhle bytost (`castCombatTricks`).
    var pumpFocus: Int?
    /// Kalkulačka boje (`CombatCalculator`): bloky zadané zvenku místo rozhodnutí AI (útočník, blokující).
    var scriptedBlocks: [(attacker: Int, blocker: Int)]?
    /// Bloky posledního boje (útočník, blokující), jak byly vyhlášené.
    var lastBlocks: [(attacker: Int, blocker: Int)] = []
    /// Hledání výhry (`WinFinder`): cíle zvolené předem podle `uid` položky zásobníku. Nenulové = za hráče rozhoduje
    /// hledání, takže engine sám nehraje ochranu ani triky. `aim` jsou cíle právě vyhodnocované položky.
    var aims: [Int: [EffectAim]]?
    var aim: [EffectAim]?
    var random: SeededRandom
    var log: [GameLogTurn]?
    /// Pořadové číslo kroku záznamu (přes všechny tahy, záhlaví tahu je taky krok, jako ve `firstLogDifference`), před kterým se uloží kopie stavu do `captured`.
    var captureBefore: Int?
    var captured: EngineGame?
    private(set) var loggedEvents = 0
    /// Jména hráčů (balíčků) do záznamu.
    let names: [String]
    /// Kolik tahů smí každý hráč odehrát, než se hra prohlásí za nerozhodnou.
    let maxTurns: Int
    var stackGuard = 0
    /// Kouzla seslaná v tomto tahu všemi hráči (storm, CR 702.40a).
    var spellsThisTurn = 0
    /// Model druhé strany karty v `cards` (adventure, transform), aby se nepřidával pořád znovu.
    var sides: [Int: Int] = [:]
    private(set) var turnCount = 0
    /// Právě se vyhodnocují efekty (cíl se vybírá doopravdy, ne jen pro odhad): platí se ward.
    var resolvingEffects = 0
    /// Zanoření při oceňování blikání (`etbValue`).
    var flickerDepth = 0
    /// Barvy kouzla nebo zdroje schopnosti, které se právě vyhodnocuje (ochrana před barvou, `EngineProtection`).
    var resolvingColors: ManaMask = 0
    /// Hráči si před důležitými rozhodnutími (co seslat, kým a na koho útočit) zkusmo dohrají
    /// každou možnost až do svého dalšího tahu a vyberou tu, po které stojí nejlíp. Ve zkušebních
    /// kopiích je vypnuté, takže se nevětví donekonečna.
    var planning = true
    /// Jen pro testy: plánují jen tato sedadla (`nil` = všichni).
    var planners: Set<Int>?
    /// Hráči, kteří při výběru kouzla nepočítají synergie (pro srovnání v testech).
    var withoutSynergy: Set<Int> = []
    /// Trénink pilota (`EnginePilot.swift`): rozhodnutí sledovaného hráče jdou přes něj. Kopie hry ho nemají.
    var pilot: PilotSession?
    /// Skóre možností z posledního zkušebního dohrání (`bestOption`), pro zdůvodnění v tréninku.
    var lastPlanningScores: [Double] = []

    /// Spouštěče „one or more …“, které už v téhle události (vyhodnocení, stavové akce, útok) proběhly (CR 603.2c).
    var batchFired: Set<Int> = []

    func plans(_ seat: Int) -> Bool { planning && (planners?.contains(seat) ?? true) }

    /// Souboj dvou balíčků bez velitele (Standard, Modern a další formáty na 60 karet): 20 životů,
    /// začínající hráč si v prvním tahu nelíže a mulligan stojí kartu.
    let duel: Bool
    /// Hra dvou hráčů (i Commander 1 na 1): začínající hráč si v prvním tahu nelíže.
    let twoPlayer: Bool
    /// Životy na začátku hry (podmínky typu „7 life more than your starting life total“).
    let startingLife: Int
    /// Na bojiště už přišla karta s trvalým bonusem podmíněným životy: po změně životů se bonusy přepočítají.
    var lifeStatics = false

    /// `life`: bez zadání 40 v Commanderu a 20 v souboji.
    init(
        decks: [EngineDeck], seed: UInt64, life: Int? = nil, maxTurns: Int = 25, log: Bool = false, planning: Bool = true,
        pilot: PilotSession? = nil
    ) {
        self.planning = planning
        self.pilot = pilot
        duel = decks.count == 2 && decks.allSatisfy { $0.commanders.isEmpty }
        twoPlayer = decks.count == 2
        let life = life ?? (duel ? 20 : 40)
        startingLife = life
        cards = []
        players = []
        random = SeededRandom(seed: seed)
        self.maxTurns = maxTurns
        self.log = log ? [] : nil
        names = decks.map(\.name)
        for (seat, deck) in decks.enumerated() {
            let offset = cards.count
            cards += deck.cards
            var player = EnginePlayer()
            player.life = life
            // Dvě políčka (velitel a partner) na každého hráče; výchozích 8 stačí jen pro čtyři.
            player.commanderDamage = [Int](repeating: 0, count: 2 * max(4, decks.count))
            player.commanders = deck.commanders.map { $0 + offset }
            player.commanderColorCount = deck.identity.count
            player.inCommandZone = deck.commanders.map { _ in true }
            player.commanderCasts = deck.commanders.map { _ in 0 }
            player.combos = deck.combos.map { $0.map { $0 + offset } }
            // Každý hráč má vlastní proud náhody na míchání: stejné semínko a stejné sloty = stejné pořadí,
            // ať se balíčky ostatních nebo jedna vyměněná karta mění jakkoli.
            var shuffle = SeededRandom(seed: seed &* 0x9E37_79B9 &+ UInt64(seat + 1) &* 0xD1B5_4A32_D192_ED03)
            var order = Array(deck.library.indices).shuffled(using: &shuffle)
            var hand = order.suffix(7).map { deck.library[$0] }
            // London mulligan: v Commanderu je první zdarma, každý další (v souboji každý) stojí kartu pod knihovnu.
            var mulligans = 0
            while mulligans < 2 {
                let keep = Self.keepable(hand.map { deck.cards[$0] })
                // Trénink pilota: nechat ruku / mulligan jako rozhodnutí (bez pilota stejné jako dřív).
                let decided = pilot?.mulligan(
                    seat: seat, names: decks.map(\.name), life: life, hand: hand.map { deck.cards[$0] },
                    library: deck.library.count - hand.count, mulligans: mulligans, duel: duel, aiKeep: keep
                ) ?? keep
                if decided { break }
                mulligans += 1
                order = Array(deck.library.indices).shuffled(using: &shuffle)
                hand = order.suffix(7).map { deck.library[$0] }
                let bottom = duel ? mulligans : mulligans - 1
                for _ in 0..<bottom where hand.count > 1 {
                    let drop = Self.worstCard(hand.map { deck.cards[$0] })
                    let slot = order.count - hand.count + drop
                    order.insert(order.remove(at: slot), at: 0)
                    hand.remove(at: drop)
                }
            }
            let kept = hand.count
            player.library = order.dropLast(min(kept, order.count)).map { deck.library[$0] + offset }
            player.hand = hand.map { $0 + offset }
            players.append(player)
        }
    }

    /// Kopie rozehrané hry pro zkušební dohrání tahů: bez záznamu a bez dalšího plánování.
    init(copying other: EngineGame) {
        batchFired = other.batchFired
        cards = other.cards
        players = other.players
        battlefield = other.battlefield
        stack = other.stack
        nextId = other.nextId
        active = other.active
        monarch = other.monarch
        finished = other.finished
        winner = other.winner
        comboWin = other.comboWin
        delayedReturns = other.delayedReturns
        random = other.random
        log = nil
        names = other.names
        maxTurns = other.maxTurns
        stackGuard = other.stackGuard
        spellsThisTurn = other.spellsThisTurn
        sides = other.sides
        turnCount = other.turnCount
        resolvingEffects = other.resolvingEffects
        resolvingColors = other.resolvingColors
        duel = other.duel
        twoPlayer = other.twoPlayer
        startingLife = other.startingLife
        lifeStatics = other.lifeStatics
        layeredHosts = other.layeredHosts
        combatRuleHosts = other.combatRuleHosts
        withoutSynergy = other.withoutSynergy
        aims = other.aims
        planning = false
    }

    func note(_ seat: Int?, _ text: @autoclosure () -> String) {
        guard log != nil, let last = log?.indices.last else { return }
        // Přehrání: stav hry těsně před zvoleným krokem záznamu (pro rozbor podezřelého rozhodnutí).
        if captureBefore == loggedEvents { captured = EngineGame(copying: self) }
        loggedEvents += 1
        log?[last].events.append(GameLogEvent(seat: seat, text: text()))
    }

    // MARK: - Běh hry

    /// Plánování dopředu (`EngineLookahead`) hraje kopie hry uvnitř tahu, takže se zásobník zanořuje hluboko.
    func run() -> EngineGameResult { onLargeStack { runGame() } }

    private func runGame() -> EngineGameResult {
        active = Int.random(in: 0..<players.count, using: &random)
        // Leyline (CR 103.6): po mulliganech začíná hru na bojišti.
        for seat in players.indices {
            for card in players[seat].hand where cards[card].leyline {
                players[seat].hand.removeAll { $0 == card }
                enter(card, controller: seat)
                note(seat, "začíná hru s \(cards[card].name) na bojišti")
            }
        }
        var safety = 0
        while !finished && safety < maxTurns * players.count * 2 {
            safety += 1
            if players[active].turns >= maxTurns { break }
            takeTurn(active)
            if finished { break }
            if players[active].alive && players[active].extraTurns > 0 {
                players[active].extraTurns -= 1
                continue
            }
            active = nextAlive(after: active)
        }
        return result()
    }

    /// Ruka, kterou zkušený hráč nechá: 2–5 zemí (u 6 karet 2–4) a se dvěma zeměmi něco levného nebo ramp.
    static func keepable(_ hand: [EngineCard]) -> Bool {
        let lands = hand.filter(\.isLand).count
        let spells = hand.filter { !$0.isLand }
        guard lands >= 2, lands <= (hand.count >= 7 ? 5 : 4) else { return false }
        if lands == 2 {
            return spells.contains { $0.manaValue <= 2 && ($0.isRamp || $0.manaValue <= 1) } || spells.filter { $0.manaValue <= 3 }.count >= 2
        }
        // Se třemi a víc zeměmi aspoň jedno kouzlo, které půjde zahrát brzy.
        return spells.contains { $0.manaValue <= lands + 1 }
    }

    /// Co dát pod knihovnu po mulliganu: přebytečnou zemi, jinak nejdražší kouzlo.
    static func worstCard(_ hand: [EngineCard]) -> Int {
        let lands = hand.indices.filter { hand[$0].isLand }
        if lands.count > 3, let land = lands.last { return land }
        let spells = hand.indices.filter { !hand[$0].isLand }
        return spells.max { hand[$0].manaValue < hand[$1].manaValue } ?? hand.count - 1
    }

    func nextAlive(after seat: Int) -> Int {
        var next = seat
        for _ in players.indices {
            next = (next + 1) % players.count
            if players[next].alive { return next }
        }
        return seat
    }

    var aliveCount: Int { players.filter(\.alive).count }

    /// Přijde karta teď klepnutá? I check land, když hráč neovládá zemi potřebného typu.
    func landEntersTapped(_ seat: Int, _ card: Int) -> Bool {
        let model = cards[card]
        if model.entersTapped { return true }
        guard !model.tappedUnless.isEmpty else { return false }
        return !battlefield.contains { permanent in
            permanent.controller == seat && permanent.types.contains(.land)
                && model.tappedUnless.contains { cards[permanent.card].isType($0) }
        }
    }

    func opponents(of seat: Int) -> [Int] {
        players.indices.filter { $0 != seat && players[$0].alive }
    }

    func result() -> EngineGameResult {
        var places = players.map(\.place)
        let left = players.indices.filter { players[$0].alive }
        for seat in left { places[seat] = 1 }
        let winnerSeat = finished ? winner : nil
        return EngineGameResult(
            winner: winnerSeat, places: places,
            turns: winnerSeat.map { players[$0].turns } ?? (finished ? players.map(\.turns).max() ?? 0 : maxTurns),
            reasons: players.map(\.lossReason), manaSpent: players.map(\.manaSpent),
            cardsDrawn: players.map(\.cardsDrawn), spellsCast: players.map(\.spellsCast),
            playerTurns: players.map(\.turns), comboWin: comboWin,
            unsupported: players.map { $0.unsupported.map { cards[$0].name }.sorted() }
        )
    }

    func takeTurn(_ seat: Int) {
        players[seat].turns += 1
        for index in players.indices {
            players[index].drawnThisTurn = 0
            players[index].milledThisTurn.removeAll()
            players[index].lostLifeThisTurn = false
            players[index].damagedThisTurn = 0
            players[index].attackedWithThisTurn = 0
            players[index].createdTokenThisTurn = false
            players[index].noncreatureCastThisTurn = 0
        }
        players[seat].landsPlayed = 0
        spellsThisTurn = 0
        for index in players.indices {
            players[index].castLastTurn = players[index].castThisTurn.count
            players[index].castThisTurn.removeAll()
        }
        // Podmínky „this turn“, „during your turn“ a „can't attack unless“ se mění se začátkem tahu.
        if battlefield.contains(where: { permanent in
            cards[permanent.card].attackUnless != nil
                || cards[permanent.card].anthems.contains { $0.minNoncreatureCasts != nil || $0.yourTurnOnly || $0.general != nil }
        }) { refreshStatics() }
        if let count = log?.count {
            if captureBefore == loggedEvents { captured = EngineGame(copying: self) }
            loggedEvents += 1
            log?.append(GameLogTurn(id: count, number: players[seat].turns, seat: seat, lives: players.map(\.life), events: []))
        }
        for index in battlefield.indices where battlefield[index].goadedBy == seat {
            battlefield[index].goadedBy = nil
        }
        if battlefield.contains(where: { $0.untilNextTurn.contains { $0.seat == seat } }) {
            for index in battlefield.indices { battlefield[index].untilNextTurn.removeAll { $0.seat == seat } }
            refreshStatics()
        }
        for index in battlefield.indices where battlefield[index].controller == seat {
            if let lock = battlefield[index].lockedBy, self.index(of: lock) != nil {
                // Zamčená bytost zůstává klepnutá.
            } else if cards[battlefield[index].card].noUntap {
                // Zůstává klepnutý (jen untap efektem).
            } else if battlefield[index].stunned {
                battlefield[index].stunned = false
            } else {
                battlefield[index].tapped = false
            }
            battlefield[index].sick = false
            battlefield[index].usedAbility = false
        }
        for index in battlefield.indices where battlefield[index].controller != seat && cards[battlefield[index].card].untapsEachUntap {
            if !battlefield[index].stunned { battlefield[index].tapped = false }
        }
        trigger(.upkeep, of: seat)
        triggerAll(.eachUpkeep, opponents: .opponentUpkeep, active: seat)
        resolveStack()
        tickSuspended(seat)
        if !(twoPlayer && turnCount == 0) {
            trigger(.drawStep, of: seat)
            resolveStack()
            let before = players[seat].hand.count
            draw(seat, 1, drawStep: true)
            if let card = players[seat].hand.last, players[seat].hand.count > before { note(seat, "lízne \(cards[card].name)") }
        }
        refreshStatics()
        snapshotTurn()
        turnCount += 1
        advanceSagas(seat)
        resolveStack()
        checkState()
        guard !finished, players[seat].alive else { return endTurn() }
        finishTurn(seat, from: .precombatMain)
    }

    enum TurnStep: Int, Comparable {
        case precombatMain, combat, postcombatMain

        static func < (lhs: TurnStep, rhs: TurnStep) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Zbytek tahu od dané fáze (i ve zkušební kopii uprostřed tahu).
    func finishTurn(_ seat: Int, from step: TurnStep) {
        func going() -> Bool { !finished && players[seat].alive }
        if step <= .precombatMain, going() {
            trigger(.precombatMain, of: seat)
            resolveStack()
            mainPhase(seat, precombat: true)
            clearFloating()
        }
        if step <= .combat, going() {
            trigger(.beginCombat, of: seat)
            returnCombatPhoenixes(seat)
            resolveStack()
            if going() { combat(seat) }
        }
        clearFloating()
        if going() {
            trigger(.postcombatMain, of: seat)
            resolveStack()
        }
        if going() { mainPhase(seat, precombat: false) }
        if going() {
            returnDelayed()
            trigger(.endStep, of: seat)
            triggerAll(.eachEndStep, opponents: .opponentEndStep, active: seat)
            if monarch == seat { draw(seat, 1) }
            resolveStack()
        }
        endTurn()
    }

    /// Hraje další tahy, dokud není znovu na tahu `seat` (nebo hra neskončí).
    func playOn(until seat: Int) {
        var safety = 0
        while !finished && safety < players.count * 2 {
            safety += 1
            if players[active].alive && players[active].extraTurns > 0 {
                players[active].extraTurns -= 1
            } else {
                active = nextAlive(after: active)
            }
            if active == seat || players[active].turns >= maxTurns { return }
            takeTurn(active)
        }
    }

    /// Ságy: v každém dalším tahu další kapitola, po poslední se obětují.
    private func advanceSagas(_ seat: Int) {
        var finishedSagas: [Int] = []
        for index in battlefield.indices where battlefield[index].controller == seat {
            let chapters = cards[battlefield[index].card].chapters
            guard !chapters.isEmpty else { continue }
            battlefield[index].loyalty += 1
            let chapter = battlefield[index].loyalty
            if chapter < chapters.count { push(chapters[chapter], controller: seat, source: battlefield[index].id) }
            if chapter >= chapters.count - 1 { finishedSagas.append(battlefield[index].id) }
        }
        resolveStack()
        for id in finishedSagas { sacrifice(id) }
    }

    func endTurn() {
        let seat = active
        respondAtEndOfTurn()
        for permanent in battlefield where permanent.exileAtEnd { remove(permanent.id, to: permanent.isToken ? .nowhere : .exile) }
        for permanent in battlefield where permanent.sacrificeAtEndStep { remove(permanent.id, to: .graveyard) }
        if players[seat].alive {
            let unlimited = battlefield.contains { $0.controller == seat && cards[$0.card].noMaxHandSize }
            while !unlimited && players[seat].hand.count > 7 { discard(seat, 1) }
        }
        for index in battlefield.indices {
            battlefield[index].damage = 0
            battlefield[index].deathtouched = false
            battlefield[index].tempPower = 0
            battlefield[index].tempToughness = 0
            battlefield[index].tempKeywords = []
            battlefield[index].tempSetPower = nil
            battlefield[index].tempSetToughness = nil
            battlefield[index].tempLostAbilities = false
            battlefield[index].protection = cards[battlefield[index].card].protectionColors
            battlefield[index].regenShields = 0
            battlefield[index].triggeredThisTurn = []
        }
        endThemeEffects()
        for owner in players.indices where !players[owner].playable.isEmpty {
            let turns = players[owner].turns
            players[owner].playable.removeAll { $0.expired(owner: owner, active: seat, turns: turns) }
        }
        clearFloating()
        checkState()
    }

    private func clearFloating() {
        for seat in players.indices { players[seat].floating.removeAll(keepingCapacity: true) }
    }
}

/// První krok, ve kterém se dva záznamy her liší: pořadové číslo kroku (přes všechny tahy) a oba texty,
/// nebo `nil`, když jsou stejné. Kontrola reprodukovatelnosti a hledání, kde se dvě verze enginu rozešly.
func firstLogDifference(_ first: [GameLogTurn], _ second: [GameLogTurn]) -> (step: Int, first: String?, second: String?)? {
    func steps(_ log: [GameLogTurn]) -> [String] {
        log.flatMap { turn in
            ["tah \(turn.number) hráče \(turn.seat), životy \(turn.lives)"] + turn.events.map { "\($0.seat.map(String.init) ?? "-"): \($0.text)" }
        }
    }
    let (a, b) = (steps(first), steps(second))
    for index in 0..<max(a.count, b.count) {
        let left = index < a.count ? a[index] : nil
        let right = index < b.count ? b[index] : nil
        if left != right { return (index, left, right) }
    }
    return nil
}

/// Karta čekající na návrat na bojiště (Avacyn, Angel of Horror).
struct DelayedReturn: Hashable, Sendable {
    var card: Int
    var seat: Int
}
