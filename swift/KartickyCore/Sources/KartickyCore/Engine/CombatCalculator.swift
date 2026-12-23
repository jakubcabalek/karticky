import Foundation

// Kalkulačka boje: stůl zadaný ručně (později z fotky) a engine spočítá, jak boj dopadne.
// Stůl se postaví jako rozehraná hra enginu, takže platí všechno, co engine o boji umí
// (first strike, double strike, trample, deathtouch, lifelink, infect, menace, ochrana, anthemy,
// aury a vybavení, spouštěče při útoku a bloku …). Každá varianta se dohraje na kopii stolu.
//
// Hledání: obránce zkusí všechna přípustná blokování a vybere to, po kterém stojí nejlíp;
// útočník zkusí útoky a ke každému počítá s nejlepší odpovědí obránce. Bez kouzel z ruky:
// triky a protikouzla kalkulačka nezná.

/// Stav stolu pro výpočet boje.
public struct CombatBoard: Sendable, Hashable {
    public struct Player: Sendable, Hashable {
        public var name: String
        public var life: Int
        public var poison: Int

        public init(name: String, life: Int, poison: Int = 0) {
            self.name = name
            self.life = life
            self.poison = poison
        }
    }

    /// Permanent na stole (bytost, aura, vybavení, anthem …).
    public struct Piece: Sendable, Hashable, Identifiable {
        public var id: Int
        public var card: CardPrinting
        /// Sedadlo hráče, který ho ovládá (index do `players`).
        public var controller: Int
        public var tapped: Bool
        /// Žetony +1/+1; záporné číslo = žetony -1/-1.
        public var counters: Int
        /// Zranění, které už tento tah dostal.
        public var damage: Int
        /// Bonus do konce tahu (pump, Giant Growth …).
        public var powerBonus: Int
        public var toughnessBonus: Int
        /// Schopnosti získané do konce tahu, anglicky malými písmeny („flying“, „first strike“ …).
        public var keywords: Set<String>
        /// Aura nebo vybavení: na kterém kusu je (`id`).
        public var attachedTo: Int?
        public var commander: Bool
        /// Přišel tento tah a nemá haste: nemůže útočit (blokovat může).
        public var summoningSick: Bool
        public var token: Bool

        public init(
            id: Int, card: CardPrinting, controller: Int, tapped: Bool = false, counters: Int = 0, damage: Int = 0,
            powerBonus: Int = 0, toughnessBonus: Int = 0, keywords: Set<String> = [], attachedTo: Int? = nil,
            commander: Bool = false, summoningSick: Bool = false, token: Bool = false
        ) {
            self.id = id
            self.card = card
            self.controller = controller
            self.tapped = tapped
            self.counters = counters
            self.damage = damage
            self.powerBonus = powerBonus
            self.toughnessBonus = toughnessBonus
            self.keywords = keywords
            self.attachedTo = attachedTo
            self.commander = commander
            self.summoningSick = summoningSick
            self.token = token
        }
    }

    public var players: [Player]
    public var pieces: [Piece]
    /// Kdo je na tahu a útočí.
    public var attacker: Int

    public init(players: [Player], pieces: [Piece], attacker: Int = 0) {
        self.players = players
        self.pieces = pieces
        self.attacker = attacker
    }
}

public struct CombatAttack: Sendable, Hashable {
    /// Útočící kus (`CombatBoard.Piece.id`).
    public var piece: Int
    /// Napadený hráč (sedadlo).
    public var defender: Int

    public init(piece: Int, defender: Int) {
        self.piece = piece
        self.defender = defender
    }
}

public struct CombatBlock: Sendable, Hashable {
    public var blocker: Int
    public var attacker: Int

    public init(blocker: Int, attacker: Int) {
        self.blocker = blocker
        self.attacker = attacker
    }
}

/// Jak boj dopadl.
public struct CombatOutcome: Sendable, Hashable {
    public var attacks: [CombatAttack]
    public var blocks: [CombatBlock]
    /// Kusy, které po boji nejsou na stole (umřely, obětovaly se …).
    public var died: [Int]
    /// Životy a jed každého hráče po boji.
    public var life: [Int]
    public var poison: [Int]
    /// Hráči, kteří bojem prohráli.
    public var eliminated: [Int]
    /// Hodnocení z pohledu útočníka (víc = lepší pro útočníka). Jen pro řazení variant.
    public var score: Double
}

/// Kalkulačka boje nad enginem. Není vláknově bezpečná; pro každý stůl nová.
public final class CombatCalculator {
    public let board: CombatBoard
    /// Karty na stole, kterým engine nerozumí celé: u nich výsledek nemusí sedět.
    public let unsupported: [String]
    /// Z toho věty, které můžou změnit výsledek boje: tyhle je potřeba uživateli přiznat.
    public let combatGaps: [CombatGap]
    /// Bytosti, jejichž síla a odolnost závisí na věcech mimo zadaný stůl.
    let guessedStats: [CardPrinting]
    let base: EngineGame
    /// Kus stolu → permanent v enginu.
    let permanentOf: [Int: Int]
    let pieceOf: [Int: Int]
    /// Strop na počet dohraných variant blokování při hledání nejlepších bloků.
    public var blockBudget = 4000
    /// Strop na počet všech dohraných variant při hledání nejlepšího útoku.
    public var attackBudget = 20000

    public init(board: CombatBoard) {
        self.board = board
        let decks = board.players.map { player in
            EngineDeck(Deck(id: player.name, name: player.name, format: "casual", createdAt: "", updatedAt: ""))
        }
        let game = EngineGame(decks: decks, seed: 1, planning: false)
        game.active = board.attacker
        // Knihovny kalkulačka nezná: neznámé karty (země bez many), ať lízání při boji nikoho neporazí.
        var unknown = EngineCard(name: "?")
        unknown.types = .land
        game.cards.append(unknown)
        for (seat, player) in board.players.enumerated() {
            game.players[seat].life = player.life
            game.players[seat].poison = player.poison
            game.players[seat].library = Array(repeating: game.cards.count - 1, count: 60)
        }
        var unsupported: [String] = []
        var combatGaps: [CombatGap] = []
        // Nejdřív to, co na ničem neleží, pak aury a vybavení (potřebují hostitele).
        let ordered = board.pieces.filter { $0.attachedTo == nil } + board.pieces.filter { $0.attachedTo != nil }
        var commanderSlots: [Int: Int] = [:]
        var permanentOf: [Int: Int] = [:]
        var pieceOf: [Int: Int] = [:]
        for piece in ordered {
            let model = EngineCard(piece.card)
            if model.support != .full, !unsupported.contains(model.name) {
                unsupported.append(model.name)
                let sentences = model.combatUnread
                if !sentences.isEmpty { combatGaps.append(CombatGap(card: model.name, sentences: sentences)) }
            }
            game.cards.append(model)
            var slot: Int?
            if piece.commander {
                slot = min(commanderSlots[piece.controller, default: 0], 1)
                commanderSlots[piece.controller, default: 0] += 1
            }
            let host = piece.attachedTo.flatMap { permanentOf[$0] }
            let id = game.enter(game.cards.count - 1, controller: piece.controller, commanderSlot: slot, token: piece.token, attachTo: host)
            permanentOf[piece.id] = id
            pieceOf[id] = piece.id
        }
        // Spouštěče z příchodu na stůl se nevyhodnocují: stůl už je, jaký je.
        game.stack = []
        for piece in board.pieces {
            guard let id = permanentOf[piece.id], let index = game.index(of: id) else { continue }
            game.battlefield[index].sick = piece.summoningSick
            game.battlefield[index].tapped = piece.tapped
            game.battlefield[index].counters = piece.counters
            game.battlefield[index].damage = piece.damage
            game.battlefield[index].tempPower = piece.powerBonus
            game.battlefield[index].tempToughness = piece.toughnessBonus
            for (name, keyword) in Abilities.names where piece.keywords.contains(name) {
                game.battlefield[index].tempKeywords.insert(keyword)
            }
        }
        game.refreshStatics()
        // „*/*“ a 0/0 s žetony při příchodu: velikost závisí na věcech, které na stole nejsou zadané. Bytost, která
        // na stole leží, žije, takže nesmí zmizet; dokud ji uživatel neupřesní, má odolnost 1.
        var guessed: [CardPrinting] = []
        for piece in board.pieces {
            guard let id = permanentOf[piece.id], let index = game.index(of: id), game.battlefield[index].isCreature else { continue }
            let unknown = piece.card.power?.contains("*") == true || piece.card.toughness?.contains("*") == true
            let missing = game.battlefield[index].toughness <= 0
            if missing { game.battlefield[index].tempToughness += 1 - game.battlefield[index].toughness }
            guard missing || (unknown && piece.powerBonus == 0 && piece.toughnessBonus == 0 && piece.counters == 0) else { continue }
            guessed.append(piece.card)
            let name = game.cards[game.battlefield[index].card].name
            if !unsupported.contains(name) { unsupported.append(name) }
        }
        game.checkState()
        game.stack = []
        base = game
        guessedStats = guessed
        self.unsupported = unsupported
        self.combatGaps = combatGaps
        self.permanentOf = permanentOf
        self.pieceOf = pieceOf
    }

    // MARK: - Kdo smí co

    /// Hráči, na které útočník může útočit.
    public var defenders: [Int] { base.opponents(of: board.attacker) }

    /// Kusy útočníka, které teď můžou útočit.
    public var possibleAttackers: [Int] {
        board.pieces.map(\.id).filter(canAttack)
    }

    public func canAttack(_ piece: Int) -> Bool {
        guard let permanent = permanent(piece), permanent.controller == board.attacker else { return false }
        return permanent.isCreature && !permanent.tapped && permanent.canAct && !permanent.has(.defender)
            && !permanent.pacified && !permanent.attackLocked
    }

    /// Smí `blocker` blokovat `attacker`? (Menace se kontroluje až u celého blokování.)
    public func canBlock(_ blocker: Int, _ attacker: Int) -> Bool {
        guard let blocking = permanent(blocker), let attacking = permanent(attacker),
              blocking.controller != attacking.controller else { return false }
        return base.canBlock(blocking, attacking)
    }

    /// Síla a odolnost kusu tak, jak je na stole (se žetony, aurami a anthemy).
    public func stats(_ piece: Int) -> (power: Int, toughness: Int)? {
        permanent(piece).map { ($0.power, $0.toughness) }
    }

    private func permanent(_ piece: Int) -> Permanent? {
        guard let id = permanentOf[piece] else { return nil }
        return base.battlefield.first { $0.id == id }
    }

    // MARK: - Dohrání

    /// Dohraje boj se zadanými útoky a bloky.
    public func resolve(attacks: [CombatAttack], blocks: [CombatBlock]) -> CombatOutcome {
        let game = EngineGame(copying: base)
        let assignment = attacks.compactMap { attack in permanentOf[attack.piece].map { (id: $0, defender: attack.defender) } }
        game.scriptedBlocks = blocks.compactMap { block in
            guard let attacker = permanentOf[block.attacker], let blocker = permanentOf[block.blocker] else { return nil }
            return (attacker, blocker)
        }
        game.attack(board.attacker, assignment)
        return outcome(game, attacks: attacks, blocks: blocks)
    }

    /// Jak by blokovala AI enginu (rychlý odhad bez prohledávání).
    public func resolveWithEngineBlocks(attacks: [CombatAttack]) -> CombatOutcome {
        let game = EngineGame(copying: base)
        let assignment = attacks.compactMap { attack in permanentOf[attack.piece].map { (id: $0, defender: attack.defender) } }
        game.attack(board.attacker, assignment)
        let blocks = assignment.flatMap { entry in
            game.lastBlocks.filter { $0.attacker == entry.id }
        }.compactMap { pair -> CombatBlock? in
            guard let attacker = pieceOf[pair.attacker], let blocker = pieceOf[pair.blocker] else { return nil }
            return CombatBlock(blocker: blocker, attacker: attacker)
        }
        return outcome(game, attacks: attacks, blocks: blocks)
    }

    private func outcome(_ game: EngineGame, attacks: [CombatAttack], blocks: [CombatBlock]) -> CombatOutcome {
        let alive = Set(game.battlefield.map(\.id))
        let died = board.pieces.map(\.id).filter { piece in permanentOf[piece].map { !alive.contains($0) } ?? false }
        let eliminated = board.players.indices.filter { !game.players[$0].alive }
        return CombatOutcome(
            attacks: attacks, blocks: blocks, died: died,
            life: game.players.map(\.life), poison: game.players.map(\.poison),
            eliminated: eliminated, score: score(game, for: board.attacker)
        )
    }

    /// Hodnota stolu pro hráče `seat`: jeho životy a bytosti proti soupeřům.
    /// Životy mají logaritmickou váhu: pět zranění při 20 životech bolí míň než při šesti.
    private func value(_ game: EngineGame, seat: Int) -> Double {
        let player = game.players[seat]
        guard player.alive else { return -1000 }
        var value = 3 * log(1 + Double(max(0, player.life)))
        value += 3 * log(1 + Double(max(0, 10 - player.poison))) - 3 * log(11)
        for permanent in game.battlefield where permanent.controller == seat && permanent.isCreature {
            value += game.threat(permanent)
        }
        return value
    }

    private func score(_ game: EngineGame, for seat: Int) -> Double {
        let others = game.players.indices.filter { $0 != seat }
        return value(game, seat: seat) - others.reduce(0) { $0 + value(game, seat: $1) }
    }

    // MARK: - Hledání

    /// Všechna přípustná blokování proti daným útokům, nebo `nil`, když jich je víc než `limit`.
    func blockOptions(for attacks: [CombatAttack], limit: Int) -> [[CombatBlock]]? {
        let attackedBy = Dictionary(grouping: attacks, by: \.defender)
        var choices: [(blocker: Int, attackers: [Int])] = []
        for piece in board.pieces {
            guard let permanent = permanent(piece.id), permanent.isCreature, permanent.controller != board.attacker else { continue }
            let targets = (attackedBy[permanent.controller] ?? []).map(\.piece).filter { canBlock(piece.id, $0) }
            if !targets.isEmpty { choices.append((piece.id, targets)) }
        }
        var total = 1
        for choice in choices {
            total *= choice.attackers.count + 1
            if total > limit * 4 { return nil }
        }
        var results: [[CombatBlock]] = [[]]
        for choice in choices {
            var next: [[CombatBlock]] = []
            for partial in results {
                next.append(partial)
                for attacker in choice.attackers {
                    next.append(partial + [CombatBlock(blocker: choice.blocker, attacker: attacker)])
                }
            }
            results = next
        }
        // Menace: buď vůbec, nebo aspoň dvěma.
        let menace = Set(attacks.map(\.piece).filter { permanent($0)?.has(.menace) ?? false })
        if !menace.isEmpty {
            results = results.filter { blocks in
                menace.allSatisfy { attacker in blocks.filter { $0.attacker == attacker }.count != 1 }
            }
        }
        return results.count <= limit ? results : nil
    }

    /// Nejlepší blokování proti daným útokům z pohledu obránců, nejlepší první.
    /// Když variant je moc, vrátí jen blokování AI enginu.
    public func bestBlocks(against attacks: [CombatAttack], count: Int = 3) -> [CombatOutcome] {
        bestBlocks(against: attacks, count: count, limit: blockBudget)
    }

    private func bestBlocks(against attacks: [CombatAttack], count: Int, limit: Int) -> [CombatOutcome] {
        guard let options = blockOptions(for: attacks, limit: limit) else {
            return [resolveWithEngineBlocks(attacks: attacks)]
        }
        let outcomes = options.map { resolve(attacks: attacks, blocks: $0) }
        // Obránci chtějí co nejnižší skóre útočníka; při shodě méně blokujících (nic zbytečně neriskovat).
        return Array(outcomes.sorted { lhs, rhs in
            lhs.score != rhs.score ? lhs.score < rhs.score : lhs.blocks.count < rhs.blocks.count
        }.prefix(count))
    }

    /// Nejlepší útoky, každý s nejlepší odpovědí obránců. Nejlepší první; mezi nimi je i „neútočit“.
    public func bestAttacks(count: Int = 3) -> [CombatOutcome] {
        let attackers = possibleAttackers
        let targets = defenders
        guard !attackers.isEmpty, !targets.isEmpty else { return [] }
        var plans: [[CombatAttack]] = []
        let total = pow(Double(targets.count + 1), Double(attackers.count))
        if total <= 512 {
            plans = [[]]
            for attacker in attackers {
                plans = plans.flatMap { plan in
                    [plan] + targets.map { plan + [CombatAttack(piece: attacker, defender: $0)] }
                }
            }
        } else {
            // Moc kombinací: neútočit, všemi na jednoho, všemi kromě jedné bytosti, jednou bytostí.
            plans = [[]]
            for target in targets {
                let all = attackers.map { CombatAttack(piece: $0, defender: target) }
                plans.append(all)
                for skipped in attackers { plans.append(all.filter { $0.piece != skipped }) }
                for single in attackers { plans.append([CombatAttack(piece: single, defender: target)]) }
            }
        }
        let perPlan = max(16, attackBudget / max(1, plans.count))
        let outcomes = plans.compactMap { plan -> CombatOutcome? in
            plan.isEmpty ? resolve(attacks: [], blocks: []) : bestBlocks(against: plan, count: 1, limit: perPlan).first
        }
        return Array(outcomes.sorted { lhs, rhs in
            lhs.score != rhs.score ? lhs.score > rhs.score : lhs.attacks.count < rhs.attacks.count
        }.prefix(count))
    }
}
