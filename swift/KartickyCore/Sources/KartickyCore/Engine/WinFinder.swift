import Foundation

// „Najdi výhru“: hledá pořadí tahů, které hru ukončí ještě v tomhle tahu.
//
// Hráč na tahu smí před bojem zahrát zemi, kouzla a schopnosti, pak zaútočit, po blocích přidat instanty
// a schopnosti a po boji dorazit kouzly. Blokuje soupeř: výhra platí, jen když vyjde proti každému bloku,
// který smí udělat (na každý může být odpověď jiná). Každá varianta se odehraje na kopii hry enginu.
// Soupeřovu ruku ani jeho odpovědi ze stolu hledání nezná.
//
// Prohlubuje se postupně (nejdřív výhra bez karet, pak s jednou …), takže najde nejkratší cestu.
// Stavy, ze kterých výhra nevede, si pamatuje; na jejich pořadí tak nezáleží.

/// Hledání výhry. Není vláknově bezpečné; pro každý stůl nové.
public final class WinFinder {
    enum Stage: Int { case main, combat, finish }
    typealias Branch = (steps: [WinStep], game: EngineGame)
    private struct Line {
        var steps: [WinStep]
        var attackers: [WinPlan.Fighter] = []
        var blockers: [WinPlan.Fighter] = []
        var replies: [WinReply] = []
    }

    /// Strop na počet odehraných variant a čas (`nil` = bez omezení času).
    public var nodeLimit = 150_000
    public var timeLimit: Double? = 12
    /// Kolik karet a schopností nejvýš před bojem / po blocích / po boji.
    var depths = (main: 5, combat: 4, finish: 4)
    /// Kolik různých bloků proti jednomu útoku nejvýš prověřit.
    var blockLimit = 3000

    let seat: Int
    let start: EngineGame
    /// Index karty v enginu → co o ní hledání ví.
    var readings: [Int: WinReading] = [:]
    /// Karty, kterým nejde věřit na slovo, smí hledání použít až ve druhém pokusu.
    var allowsUncertain = false
    var goal: [Int] = []
    /// Bytosti, u kterých stůl nezná sílu a odolnost.
    private let guessed: [WinPlan.Doubt]

    private var nodes = 0
    private var budget = 0
    private var deadline: Date?
    private let stop: WinStop
    /// Došel limit variant nebo čas: hledání končí.
    private var exhausted = false
    /// Něco se neprověřilo celé (moc bloků, cílů nebo útoků): „nenašel jsem“ neznamená „není“.
    var truncated = false
    /// Hloubka něco uřízla, má smysl hledat hlouběji.
    private var deeper = false
    private var failedMain: [Int: Int] = [:]
    private var failedCombat: Set<Int> = []
    private var failedTricks: [Int: Int] = [:]
    private var failedFinish: [Int: Int] = [:]

    public convenience init(board: WinBoard) { self.init(board: board, stop: WinStop()) }

    init(board: WinBoard, stop: WinStop) {
        self.stop = stop
        seat = board.table.attacker
        let calculator = CombatCalculator(board: board.table)
        start = EngineGame(copying: calculator.base)
        start.aims = [:]
        guessed = calculator.guessedStats.map {
            .init(card: $0.printedName ?? $0.name, text: "Síla a odolnost závisí na hře. Zadej ji v úpravě karty (žetony nebo bonus).")
        }
        for piece in board.table.pieces {
            guard let id = calculator.permanentOf[piece.id], let permanent = start.battlefield.first(where: { $0.id == id }) else { continue }
            readings[permanent.card] = WinReading(piece.card, model: start.cards[permanent.card])
        }
        for card in board.hand {
            let model = EngineCard(card.card)
            start.cards.append(model)
            readings[start.cards.count - 1] = WinReading(card.card, model: model)
            start.players[seat].hand.append(start.cards.count - 1)
        }
        for symbol in WinBoard.manaSymbols {
            let mask = symbol == "*" ? ManaBit.anyColor : ManaBit.mask([symbol])
            start.players[seat].floating += Array(repeating: mask, count: max(0, board.mana[symbol] ?? 0))
        }
        start.players[seat].landsPlayed = board.landPlayed ? 1 : 0
        dropOpponentChoices()
    }

    /// Co závisí na volbě soupeře nebo na náhodě (oběť dle výběru, hlasování, kostky), se do výhry nepočítá.
    private func dropOpponentChoices() {
        for index in start.cards.indices {
            start.cards[index].annihilator = 0
            for (event, effects) in start.cards[index].triggers {
                start.cards[index].triggers[event] = effects.filter { !Self.unpredictable($0) }
            }
        }
    }

    static func unpredictable(_ effect: Effect) -> Bool {
        switch effect {
        case .edict, .edictLostLifeGreatestPower, .vote, .voteExile, .dice, .discover, .tutor, .copySpell: true
        case .conditional(_, let inner), .payThen(_, let inner), .ifActiveHasMore(_, let inner): inner.contains(where: unpredictable)
        default: false
        }
    }

    // MARK: - Hledání

    public func search() -> WinSearchResult { onLargeStack { run() } }

    /// Hledání mimo hlavní vlákno; zrušení úlohy ho zastaví.
    public static func find(_ board: WinBoard) async -> WinSearchResult {
        let stop = WinStop()
        return await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { WinFinder(board: board, stop: stop).search() }.value
        } onCancel: {
            stop.set()
        }
    }

    private func run() -> WinSearchResult {
        let opponents = start.opponents(of: seat)
        guard !opponents.isEmpty, start.players[seat].alive else { return .notFound(complete: true) }
        deadline = timeLimit.map { Date().addingTimeInterval($0) }
        // Nejdřív celá hra, pak aspoň jeden soupeř (napřed ten s nejmíň životy).
        var goals = [opponents]
        if opponents.count > 1 {
            goals += opponents.sorted { start.players[$0].life < start.players[$1].life }.map { [$0] }
        }
        let uncertain = start.players[seat].hand.contains { !(readings[$0]?.certain ?? true) }
        var complete = true
        let share = nodeLimit / (goals.count * (uncertain ? 2 : 1))
        for goal in goals {
            for allows in uncertain ? [false, true] : [false] {
                self.goal = goal
                allowsUncertain = allows
                nodes = 0
                (failedMain, failedCombat, failedTricks, failedFinish) = ([:], [], [:], [:])
                exhausted = false
                truncated = false
                if let line = deepen(limit: share) {
                    return .found(plan(line, endsGame: goal.count == opponents.count))
                }
                if exhausted || truncated { complete = false }
            }
        }
        return .notFound(complete: complete)
    }

    private func deepen(limit: Int) -> Line? {
        budget = limit
        for depth in 0...depths.main {
            deeper = false
            for branch in settle(copy(start)) {
                if let line = solveMain(branch.game, depth: depth) { return prefixed(branch.steps, line) }
            }
            if exhausted || !deeper { return nil }
        }
        truncated = true
        return nil
    }

    /// Kopie hry pro další variantu (počítá se do limitu).
    func copy(_ game: EngineGame) -> EngineGame {
        nodes += 1
        if nodes > budget { exhausted = true }
        if nodes % 128 == 0, stop.isSet || deadline.map({ Date() > $0 }) == true { exhausted = true }
        return EngineGame(copying: game)
    }

    private func won(_ game: EngineGame) -> Bool {
        game.players[seat].alive && goal.allSatisfy { !game.players[$0].alive }
    }

    private func lost(_ game: EngineGame) -> Bool { game.finished || !game.players[seat].alive }

    private func prefixed(_ steps: [WinStep], _ line: Line) -> Line {
        var line = line
        line.steps = steps + line.steps
        return line
    }

    private func solveMain(_ game: EngineGame, depth: Int) -> Line? {
        if won(game) { return Line(steps: []) }
        if lost(game) || exhausted { return nil }
        let key = stateKey(game)
        if let failed = failedMain[key], failed >= depth { return nil }
        if !failedCombat.contains(key) {
            if let steps = solveFinish(game) { return Line(steps: steps) }
            if let line = solveCombat(game) { return line }
            if !exhausted { failedCombat.insert(key) }
        }
        let options = plays(game, stage: .main)
        if depth == 0 {
            if !options.isEmpty { deeper = true }
            return nil
        }
        for option in options {
            if let line = solveMain(option.game, depth: depth - 1) { return prefixed(option.steps, line) }
            if exhausted { return nil }
        }
        failedMain[key] = depth
        return nil
    }

    // MARK: - Dorazit kouzly (bez boje nebo po něm)

    private func solveFinish(_ game: EngineGame) -> [WinStep]? {
        for depth in 0...depths.finish {
            if let steps = finish(game, depth: depth) { return steps }
            if exhausted { return nil }
        }
        return nil
    }

    private func finish(_ game: EngineGame, depth: Int) -> [WinStep]? {
        if won(game) { return [] }
        if depth == 0 || lost(game) || exhausted { return nil }
        let key = stateKey(game)
        if let failed = failedFinish[key], failed >= depth { return nil }
        for option in plays(game, stage: .finish) {
            if let steps = finish(option.game, depth: depth - 1) { return option.steps + steps }
            if exhausted { return nil }
        }
        failedFinish[key] = depth
        return nil
    }

    // MARK: - Boj

    private func solveCombat(_ game: EngineGame) -> Line? {
        let ready = game.battlefield.filter { creature in
            creature.controller == seat && creature.isCreature && !creature.tapped && creature.canAct
                && !creature.has(.defender) && !creature.pacified && !creature.attackLocked
        }
        guard !ready.isEmpty else { return nil }
        let combat = copy(game)
        combat.trigger(.beginCombat, of: seat)
        combat.queuePartyCombat(seat)
        for opening in settle(combat) where !lost(opening.game) {
            for attack in attacks(ready, in: opening.game) {
                let declared = copy(opening.game)
                guard declared.declareAttack(seat, attack) else { continue }
                let step = attackStep(declared)
                for branch in settle(declared) {
                    if won(branch.game) { return Line(steps: opening.steps + [step] + branch.steps) }
                    if lost(branch.game) || exhausted { continue }
                    if let line = solveBlocks(branch.game) { return prefixed(opening.steps + [step] + branch.steps, line) }
                }
                if exhausted { return nil }
            }
        }
        return nil
    }

    /// Které útoky zkusit: všemi, bez bytostí s manou nebo schopností za tapnutí a samostatně.
    private func attacks(_ ready: [Permanent], in game: EngineGame) -> [[(id: Int, defender: Int)]] {
        let targets = goal.filter { game.players[$0].alive }
        guard let first = targets.first else { return [] }
        var groups: [[Permanent]] = [ready]
        func add(_ group: [Permanent]) {
            if !group.isEmpty, !groups.contains(where: { $0.map(\.id) == group.map(\.id) }) { groups.append(group) }
        }
        add(ready.filter(\.mana.isEmpty))
        add(ready.filter { creature in creature.mana.isEmpty && !game.cards[creature.card].activated.contains(where: \.tap) })
        let bonus = game.aloneBonus(seat)
        if bonus.power > 0 || !bonus.keywords.isEmpty || game.combatLimit(attack: true) != nil { ready.forEach { add([$0]) } }
        if targets.count == 1 { return groups.map { $0.map { ($0.id, first) } } }
        // Víc soupeřů najednou: všechna rozdělení útočníků, dokud jich není moc.
        var result: [[(id: Int, defender: Int)]] = []
        for group in groups {
            guard pow(Double(targets.count), Double(group.count)) <= 300 else {
                truncated = true
                result += targets.map { target in group.map { ($0.id, target) } }
                continue
            }
            var splits: [[(id: Int, defender: Int)]] = [[]]
            for creature in group {
                splits = splits.flatMap { split in targets.map { split + [(creature.id, $0)] } }
            }
            result += splits
        }
        return result
    }

    private func attackStep(_ game: EngineGame) -> WinStep {
        let attackers = game.battlefield.filter { $0.attacking != nil }
        let several = game.opponents(of: seat).count > 1
        let text = Dictionary(grouping: attackers) { $0.attacking ?? 0 }.sorted { $0.key < $1.key }.map { defender, group in
            let names = joined(group.map { name($0, in: game) })
            return several ? "\(names) na hráče \(game.names[defender])" : names
        }.joined(separator: "; ")
        return WinStep(kind: .attack, text: "Zaútoč: \(text).")
    }

    /// Výhra musí vyjít proti každému bloku.
    private func solveBlocks(_ game: EngineGame) -> Line? {
        let attackers = game.battlefield.filter { $0.attacking != nil }
        // Neblokovat smí soupeř vždycky: když nestačí ani to, útok nevyhraje.
        guard let open = answer(game, blocks: []) else { return nil }
        var kinds: [Int: Int] = [:]
        var seen: [String: Int] = [:]
        let blockers = game.battlefield.compactMap { blocker -> WinPlan.Fighter? in
            let targets = attackers.filter { $0.attacking == blocker.controller && game.canBlock(blocker, $0) }.map(\.id)
            guard !targets.isEmpty else { return nil }
            let look = appearance(blocker, in: game)
            let kind = seen[look] ?? blocker.id
            seen[look] = kind
            kinds[blocker.id] = kind
            return WinPlan.Fighter(id: blocker.id, name: name(blocker, in: game), kind: kind, canBlock: targets)
        }
        guard let options = blockOptions(blockers, attackers: attackers, limit: game.combatLimit(attack: false)) else {
            truncated = true
            return nil
        }
        // Nejdřív bloky, které zastaví nejvíc síly: u nich se plán, který nevyjde, pozná nejdřív.
        let power = Dictionary(uniqueKeysWithValues: attackers.map { ($0.id, $0.power) })
        func stopped(_ blocks: [WinReply.Block]) -> Int { Set(blocks.map(\.attacker)).reduce(0) { $0 + (power[$1] ?? 0) } }
        let order = options.filter { !$0.isEmpty }.map { (blocks: $0, stopped: stopped($0)) }.sorted {
            $0.stopped != $1.stopped ? $0.stopped > $1.stopped : $0.blocks.count < $1.blocks.count
        }
        var replies = [WinReply(blocks: [], steps: open)]
        for option in order {
            guard let steps = answer(game, blocks: option.blocks) else { return nil }
            replies.append(WinReply(blocks: option.blocks, steps: steps))
        }
        return Line(
            steps: [], attackers: attackers.map { .init(id: $0.id, name: name($0, in: game), kind: $0.id) }, blockers: blockers, replies: replies
        )
    }

    /// Všechny přípustné bloky; ze stejných blokařů jen jedno pořadí. `nil` = je jich moc.
    private func blockOptions(_ blockers: [WinPlan.Fighter], attackers: [Permanent], limit: Int?) -> [[WinReply.Block]]? {
        var partial: [(blocks: [WinReply.Block], last: [Int: Int])] = [([], [:])]
        for blocker in blockers {
            var next = partial.map { option in
                // Stejný blokař po tomhle už taky neblokuje.
                var option = option
                option.last[blocker.kind] = Int.max
                return option
            }
            for option in partial {
                for target in blocker.canBlock where target >= option.last[blocker.kind] ?? Int.min {
                    if let limit, option.blocks.count >= limit { continue }
                    var last = option.last
                    last[blocker.kind] = target
                    next.append((option.blocks + [.init(blocker: blocker.id, attacker: target)], last))
                }
            }
            partial = next
            if partial.count > blockLimit * 2 { return nil }
        }
        let menace = attackers.filter { $0.has(.menace) }.map(\.id)
        let options = partial.map(\.blocks).filter { blocks in
            menace.allSatisfy { attacker in blocks.filter { $0.attacker == attacker }.count != 1 }
        }
        return options.count <= blockLimit ? options : nil
    }

    /// Kroky, které vyhrají při daných blocích.
    private func answer(_ game: EngineGame, blocks: [WinReply.Block]) -> [WinStep]? {
        let blocked = copy(game)
        blocked.scriptedBlocks = blocks.map { ($0.attacker, $0.blocker) }
        blocked.blockStep(seat)
        for branch in settle(blocked) {
            for depth in 0...depths.combat {
                if let steps = tricks(branch.game, depth: depth) { return branch.steps + steps }
                if exhausted { return nil }
            }
        }
        return nil
    }

    private func tricks(_ game: EngineGame, depth: Int) -> [WinStep]? {
        if won(game) { return [] }
        if lost(game) || exhausted { return nil }
        let key = stateKey(game)
        if let failed = failedTricks[key], failed >= depth { return nil }
        if depth == 0 {
            let damage = copy(game)
            damage.damageStep(seat)
            if won(damage) { return [] }
            if !lost(damage), let steps = solveFinish(damage) {
                return steps.map { WinStep(kind: $0.kind, text: "Po boji \($0.text.prefix(1).lowercased())\($0.text.dropFirst())") }
            }
        } else {
            for option in plays(game, stage: .combat) {
                if let steps = tricks(option.game, depth: depth - 1) { return option.steps + steps }
                if exhausted { return nil }
            }
        }
        if !exhausted { failedTricks[key] = depth }
        return nil
    }

    // MARK: - Zásobník

    /// Vyhodnotí zásobník; u vlastních spouštěčů s cílem se větví podle cíle.
    func settle(_ game: EngineGame) -> [Branch] {
        var open: [Branch] = [([], game)]
        var done: [Branch] = []
        while let (steps, game) = open.popLast() {
            var guardCount = 0
            var split = false
            while let top = game.stack.last, !game.finished, guardCount < 200 {
                guardCount += 1
                if top.controller == seat, top.card == nil, game.aims?[top.uid] == nil {
                    let options = aims(top.effects, in: game, source: top.source, stage: game.isCombat ? .combat : .main, x: top.x)
                    game.aims?[top.uid] = []
                    if let options, options.count > 1 || options.first?.isEmpty == false {
                        for option in options.reversed() {
                            let branch = options.count == 1 ? game : copy(game)
                            branch.aims?[top.uid] = option
                            let source = top.source.flatMap { id in game.battlefield.first { $0.id == id } }.map { name($0, in: game) }
                            let step = WinStep(kind: .choice, text: "Spustí se \(source ?? "schopnost")\(describe(option, in: game)).")
                            open.append((steps + [step], branch))
                        }
                        split = true
                        break
                    }
                }
                game.stack.removeLast()
                game.batchFired = []
                game.resolve(top)
                game.checkState()
            }
            if !split { done.append((steps, game)) }
        }
        return done
    }

    // MARK: - Popis

    func title(_ card: Int, in game: EngineGame) -> String { readings[card]?.title ?? game.cards[card].name }
    func name(_ permanent: Permanent, in game: EngineGame) -> String { title(permanent.printed ?? permanent.card, in: game) }

    func joined(_ names: [String]) -> String {
        names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " a " + names[names.count - 1]
    }

    func describe(_ aims: [EffectAim], in game: EngineGame) -> String {
        var names: [String] = []
        for aim in aims {
            if let player = aim.player { names.append(game.names[player]) }
            names += aim.permanents.compactMap { id in game.battlefield.first { $0.id == id }.map { name($0, in: game) } }
        }
        let unique = names.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return unique.isEmpty ? "" : ", cíl \(joined(unique))"
    }

    private func plan(_ line: Line, endsGame: Bool) -> WinPlan {
        let used = start.players[seat].hand.filter { card in
            let title = title(card, in: start)
            return (line.steps + line.replies.flatMap(\.steps)).contains { $0.text.contains(title) }
        }
        var toCheck = guessed
        for permanent in start.battlefield {
            let doubts = readings[permanent.card]?.doubt
            guard let doubt = permanent.controller == seat ? doubts?.mine : doubts?.theirs else { continue }
            toCheck.append(.init(card: name(permanent, in: start), text: doubt))
        }
        toCheck += used.filter { !(readings[$0]?.certain ?? true) }.map { card in
            .init(card: title(card, in: start), text: start.cards[card].unread.first ?? readings[card]?.text ?? "")
        }
        let responses = start.battlefield.compactMap { permanent -> WinPlan.Doubt? in
            guard permanent.controller != seat, !permanent.abilitiesLost, let response = readings[permanent.card]?.response,
                  !permanent.tapped || !response.contains("{T}") else { return nil }
            return .init(card: name(permanent, in: start), text: response)
        }
        func distinct(_ doubts: [WinPlan.Doubt]) -> [WinPlan.Doubt] {
            doubts.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        }
        return WinPlan(
            defeated: goal, endsGame: endsGame, steps: line.steps, attackers: line.attackers, blockers: line.blockers, replies: line.replies,
            toCheck: distinct(toCheck), responses: distinct(responses)
        )
    }

    // MARK: - Stavy

    /// Jak permanent vypadá: dva se stejným popisem jsou zaměnitelné.
    func appearance(_ permanent: Permanent, in game: EngineGame) -> String {
        let attached = game.battlefield.contains { $0.attachedTo == permanent.id }
        let parts = [
            game.cards[permanent.card].name, "\(permanent.controller)", "\(permanent.power)/\(permanent.toughness)", "\(permanent.damage)",
            "\(permanent.counters)", "\(permanent.keywords.rawValue)", "\(permanent.tapped)", "\(permanent.isToken)", "\(permanent.bonusWard)",
            permanent.commanderSlot != nil || attached || !permanent.blockedBy.isEmpty || permanent.attacking != nil ? "\(permanent.id)" : "",
        ]
        return parts.joined(separator: "|")
    }

    private func stateKey(_ game: EngineGame) -> Int {
        var hasher = Hasher()
        for permanent in game.battlefield {
            hasher.combine(permanent.id)
            hasher.combine(permanent.card)
            hasher.combine(permanent.controller)
            hasher.combine(permanent.tapped)
            hasher.combine(permanent.sick)
            hasher.combine(permanent.damage)
            hasher.combine(permanent.counters)
            hasher.combine(permanent.power)
            hasher.combine(permanent.toughness)
            hasher.combine(permanent.keywords)
            hasher.combine(permanent.protection)
            hasher.combine(permanent.attachedTo)
            hasher.combine(permanent.usedAbility)
            hasher.combine(permanent.cantBlock)
            hasher.combine(permanent.attacking)
            hasher.combine(permanent.blocked)
            hasher.combine(permanent.blockedBy)
            hasher.combine(permanent.named)
            hasher.combine(permanent.loyalty)
            hasher.combine(permanent.triggeredThisTurn)
        }
        for player in game.players {
            hasher.combine(player.life)
            hasher.combine(player.poison)
            hasher.combine(player.alive)
            hasher.combine(player.commanderDamage)
            hasher.combine(player.energy)
        }
        let me = game.players[seat]
        hasher.combine(me.hand.sorted())
        hasher.combine(me.floating.sorted())
        hasher.combine(me.graveyard.count)
        hasher.combine(me.landsPlayed)
        hasher.combine(me.castThisTurn.count)
        hasher.combine(game.fogged)
        return hasher.finalize()
    }
}

/// Zastavení hledání zvenčí. Hledání běží na vlastním vlákně, kde `Task.isCancelled` nic neví.
final class WinStop: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    var isSet: Bool { lock.withLock { stopped } }
    func set() { lock.withLock { stopped = true } }
}
