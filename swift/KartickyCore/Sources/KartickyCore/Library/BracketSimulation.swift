import Foundation

// Simulace her proti balíčkům bracketu 1, 2 a 3: kolik her z několika set by balíček vyhrál
// u stolu čtyř hráčů. Vyrovnaný stůl je kolem 25 % (každý ze čtyř vyhraje čtvrtinu her).
//
// Je to odhad, ne celá pravidla Magicu:
//  - Tvůj balíček se odehraje sám (goldfish): míchání, mulligan při 0–1 nebo 6–7 zemích, jedna země
//    za tah, mana ze zemí a zdrojů (`manaProduction`), kouzla od zdrojů many a pak od nejdražšího,
//    ramp do země, lízání karet, útok všemi bytostmi, které už můžou (velitel se počítá i do 21
//    commander damage), ztráta životů soupeřů z kouzel. Balíček „vyhraje“ v tahu, kdy dá dohromady
//    zranění za dvě třetiny ze 3 × 40 životů (soupeři se zraňují i navzájem), nebo když má pohromadě kombinaci dvou karet a manu na ni.
//  - Soupeři: délka hry podle toho, co brackety slibují (Bracket 1 aspoň 9 tahů, 2 aspoň 8,
//    3 aspoň 6), rozptýlená kolem typické hodnoty (už i s interakcí). Tvoje sólo hra se náhodně o 0–2 tahy
//    prodlouží interakcí soupeřů. Ve stejném tahu rozhodne pořadí u stolu.
// Výsledek je stejný pro stejný balíček (pevné semínko náhody).

/// Generátor náhodných čísel s pevným semínkem (SplitMix64), ať simulace dává pořád stejný výsledek.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Výsledky proti balíčkům jednoho bracketu.
public struct BracketMatchup: Hashable, Sendable {
    public var bracket: Int
    public var games: Int
    public var wins: Int
    public var winRate: Double { games > 0 ? Double(wins) / Double(games) : 0 }

    /// 95% interval spolehlivosti (Wilsonův): kde skutečný podíl výher nejspíš leží.
    public var confidence: ClosedRange<Double> {
        guard games > 0 else { return 0...1 }
        let n = Double(games), p = winRate, z = 1.96
        let center = (p + z * z / (2 * n)) / (1 + z * z / n)
        let margin = z * ((p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()) / (1 + z * z / n)
        return max(0, center - margin)...min(1, center + margin)
    }

    public init(bracket: Int, games: Int, wins: Int) {
        self.bracket = bracket
        self.games = games
        self.wins = wins
    }
}

public struct BracketSimulation: Hashable, Sendable {
    /// Proti Bracketu 1, 2 a 3.
    public var matchups: [BracketMatchup]
    /// Ve kterém tahu balíček sám (bez soupeřů) obvykle dohraje: medián, `nil` když většinou nedohraje.
    public var typicalFinishTurn: Int?
    /// Kolik samostatných her balíček do 20. tahu nedohrál.
    public var unfinished: Int
    /// Kolik her vyhrála kombinace dvou karet.
    public var comboWins: Int
    /// Kam balíček podle simulace patří (1–4): bracket, proti kterému je nejblíž vyrovnaným 25 %;
    /// 4, když i proti Bracketu 3 vyhrává víc než 40 % her.
    public var playsLike: Int
    public var totalGames: Int { matchups.reduce(0) { $0 + $1.games } }

    public init(matchups: [BracketMatchup], typicalFinishTurn: Int?, unfinished: Int, comboWins: Int, playsLike: Int) {
        self.matchups = matchups
        self.typicalFinishTurn = typicalFinishTurn
        self.unfinished = unfinished
        self.comboWins = comboWins
        self.playsLike = playsLike
    }
}

/// Vyrovnaný stůl čtyř hráčů.
public let fairWinRate = 0.25

/// Typická délka hry soupeřů v bracketu (průměr a rozptyl v tazích). Pořadí a odstupy podle toho,
/// co brackety slibují (1 aspoň 9 tahů, 2 aspoň 8, 3 aspoň 6); hodnoty jsou posunuté na tempo této
/// simulace, která nepočítá tokeny, posilování ani efekty bytostí, takže balíčky v ní dohrávají
/// pomaleji než ve skutečnosti. Obyčejný balíček s křivkou jako precon tak vyjde kolem 25 % proti
/// Bracketu 2. Až simulaci nahradí herní engine, soupeři budou skutečné balíčky.
let opponentFinish: [Int: (mean: Double, spread: Double)] = [
    1: (13.0, 1.8),
    2: (11.5, 1.6),
    3: (9.5, 1.5),
]

private let lastTurn = 20

/// Kolik zranění musí balíček sám udělat, aby vyhrál: tři soupeři po 40 životech, ale soupeři se
/// ve hře čtyř hráčů zraňují i navzájem, takže vítěz obvykle udělá zhruba dvě třetiny.
let tableDamage = 80.0

/// Simuluje `gamesPerBracket` her proti každému z bracketů 1–3 (výchozí 200, celkem 600).
public func simulateBrackets(_ deck: Deck, gamesPerBracket: Int = 200, seed: UInt64 = 0x4B61_7274) -> BracketSimulation {
    var random = SeededRandom(seed: seed ^ UInt64(truncatingIfNeeded: deckSignature(deck)))
    let model = SimulatedDeck(deck)
    var finishes: [Int] = []
    var comboWins = 0
    var matchups: [BracketMatchup] = []
    for bracket in 1...3 {
        let (mean, spread) = opponentFinish[bracket]!
        var wins = 0
        for _ in 0..<gamesPerBracket {
            let run = model.play(using: &random)
            finishes.append(run.turn)
            // Interakce u stolu: tvoje hra je sólo, tak se protáhne o 0–2 tahy (délky her soupeřů
            // už interakci obsahují).
            let mine = run.turn > lastTurn ? Int.max : run.turn + Int.random(in: 0...2, using: &random)
            var turns = [mine]
            for _ in 0..<3 {
                let base = normal(mean: mean, spread: spread, using: &random)
                turns.append(max(4, Int(base.rounded())))
            }
            // Pořadí u stolu: ve stejném tahu vyhraje ten, kdo je na tahu dřív.
            let seats = Array(0..<4).shuffled(using: &random)
            let winner = (0..<4).min { lhs, rhs in
                turns[lhs] != turns[rhs] ? turns[lhs] < turns[rhs] : seats[lhs] < seats[rhs]
            }!
            if winner == 0 {
                wins += 1
                if run.combo { comboWins += 1 }
            }
        }
        matchups.append(BracketMatchup(bracket: bracket, games: gamesPerBracket, wins: wins))
    }
    let sorted = finishes.sorted()
    let unfinished = sorted.filter { $0 > lastTurn }.count
    let median = sorted.isEmpty ? lastTurn + 1 : sorted[sorted.count / 2]
    let typical = median <= lastTurn ? median : nil
    return BracketSimulation(
        matchups: matchups, typicalFinishTurn: typical, unfinished: unfinished, comboWins: comboWins,
        playsLike: playsLike(matchups)
    )
}

/// Bracket, proti kterému je balíček nejblíž vyrovnaným 25 %; 4, když i Bracket 3 poráží moc často.
func playsLike(_ matchups: [BracketMatchup]) -> Int {
    guard let third = matchups.first(where: { $0.bracket == 3 }) else { return 2 }
    if third.winRate > 0.40 { return 4 }
    return matchups.min { abs($0.winRate - fairWinRate) < abs($1.winRate - fairWinRate) }?.bracket ?? 2
}

/// Normální rozdělení (Box–Muller).
private func normal<G: RandomNumberGenerator>(mean: Double, spread: Double, using random: inout G) -> Double {
    let first = Double.random(in: Double.ulpOfOne..<1, using: &random)
    let second = Double.random(in: 0..<1, using: &random)
    return mean + spread * (-2 * log(first)).squareRoot() * cos(2 * .pi * second)
}

/// Otisk balíčku pro semínko: stejné karty dají stejný výsledek, jiný balíček jiný.
private func deckSignature(_ deck: Deck) -> Int {
    var hash: UInt64 = 1_469_598_103_934_665_603
    for entry in (deck.commander + deck.main).sorted(by: { $0.card.name < $1.card.name }) {
        for byte in "\(entry.card.name)×\(entry.quantity);".utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }
    return Int(truncatingIfNeeded: hash)
}

// MARK: - Balíček v simulaci

/// Co simulace o kartě potřebuje, spočítané jednou (texty se nečtou v každé hře znova).
struct SimulatedCard: Sendable {
    var name: String
    var cost: ManaCost
    var isLand: Bool
    var entersTapped: Bool
    var production: [ManaUnit]
    var isCreature: Bool
    var isPermanent: Bool
    var power: Int
    var haste: Bool
    /// Ramp: dá na bojiště další zemi.
    var rampLands: Int
    /// Kolik karet lízne kouzlo (jen instanty a sorcery).
    var draws: Int
    /// O kolik životů přijde každý soupeř (jen instanty a sorcery).
    var drain: Int

    init(_ card: CardPrinting, commanderIdentity: Set<String>) {
        let front = card.typeLine.components(separatedBy: " // ")[0]
        let text = (card.oracleText ?? "").lowercased()
        name = card.name
        cost = ManaCost(card.manaCost)
        isLand = containsWord(front, "Land")
        entersTapped = KartickyCore.entersTapped(card)
        production = manaProduction(card, commanderIdentity: commanderIdentity)
        isCreature = containsWord(front, "Creature")
        isPermanent = ["Creature", "Artifact", "Enchantment", "Planeswalker", "Battle", "Land"].contains { containsWord(front, $0) }
        power = isCreature ? (Int(card.power ?? "") ?? 2) : 0
        haste = card.keywords.contains("Haste")
        let ramp = !isLand && text.range(
            of: #"search your library for [^.]*lands?\b[^.]*onto the battlefield"#, options: .regularExpression
        ) != nil
        rampLands = ramp ? (text.contains("two basic land") && !text.contains("other into your hand") ? 2 : 1) : 0
        let instantOrSorcery = !isPermanent
        draws = instantOrSorcery ? Self.number(after: "draw ", before: " card", in: text) : 0
        drain = instantOrSorcery ? Self.drainAmount(text) : 0
    }

    private static let numbers = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7]

    /// Číslo slovy nebo číslicí mezi dvěma texty („draw two cards“ → 2).
    static func number(after prefix: String, before suffix: String, in text: String) -> Int {
        guard let range = text.range(of: prefix + #"(a|one|two|three|four|five|six|seven|\d+)"# + suffix, options: .regularExpression)
        else { return 0 }
        let word = text[range].dropFirst(prefix.count).dropLast(suffix.count)
        return numbers[String(word)] ?? Int(word) ?? 0
    }

    static func drainAmount(_ text: String) -> Int {
        let loses = number(after: "each opponent loses ", before: " life", in: text)
        let damage = number(after: "deals ", before: " damage to each opponent", in: text)
        return max(loses, damage)
    }
}

/// Výsledek jedné samostatné hry.
struct SimulatedRun {
    /// Tah, ve kterém balíček dohrál (víc než `lastTurn` = nedohrál).
    var turn: Int
    var combo: Bool
}

struct SimulatedDeck: Sendable {
    var library: [Int]
    var commanders: [Int]
    var cards: [SimulatedCard]
    /// Kombinace dvou karet jako indexy karet v `cards`.
    var combos: [[Int]]
    /// Kouzla, která nezůstanou na bojišti a jsou součástí kombinace: drží se v ruce na kombinaci.
    var heldForCombo: Set<Int>
    /// Země z rampu dá některou z barev, které dávají země balíčku (základní země jeho barev).
    var identityUnit: ManaUnit

    init(_ deck: Deck) {
        let identity = Set(deck.commander.flatMap(\.card.colorIdentity))
        var cards: [SimulatedCard] = []
        var index: [String: Int] = [:]
        func add(_ entry: CardEntry) -> Int {
            if let known = index[entry.card.name] { return known }
            cards.append(SimulatedCard(entry.card, commanderIdentity: identity))
            index[entry.card.name] = cards.count - 1
            return cards.count - 1
        }
        commanders = deck.commander.map(add)
        library = deck.main.flatMap { entry in Array(repeating: add(entry), count: entry.quantity) }
        self.cards = cards
        let colors = Set(cards.filter(\.isLand).flatMap { $0.production.flatMap { $0 } }).subtracting(["C"])
        identityUnit = colors.isEmpty ? ["C"] : colors
        var frontIndex = index
        for (name, value) in index where name.contains(" // ") {
            frontIndex[name.components(separatedBy: " // ")[0]] = value
        }
        combos = twoCardCombos.compactMap { combo in
            let pieces = combo.cards.compactMap { frontIndex[$0] }
            return pieces.count == combo.cards.count ? pieces : nil
        }
        heldForCombo = Set(combos.flatMap { $0 }.filter { !cards[$0].isPermanent })
    }

    private struct Source {
        var units: [ManaUnit]
        var ready: Int
    }

    private struct Attacker {
        var power: Int
        var ready: Int
        var commander: Bool
    }

    /// Jedna samostatná hra od míchání po výhru (nebo `lastTurn`).
    func play<G: RandomNumberGenerator>(using random: inout G) -> SimulatedRun {
        var deck = library.shuffled(using: &random)
        var hand = Array(deck.prefix(7))
        let lands = hand.filter { cards[$0].isLand }.count
        if lands < 2 || lands > 5 {
            // Mulligan (v Commanderu první zdarma): nová sedmička.
            deck.shuffle(using: &random)
            hand = Array(deck.prefix(7))
        }
        deck.removeFirst(min(7, deck.count))
        var commandZone = commanders
        var casts: [Int: Int] = [:]
        var sources: [Source] = []
        var attackers: [Attacker] = []
        var battlefield = Set<Int>()
        var damage = 0.0

        for turn in 1...lastTurn {
            if !deck.isEmpty { hand.append(deck.removeFirst()) }
            // Země: nejdřív taková, která přijde odklepnutá.
            let landsInHand = hand.indices.filter { cards[hand[$0]].isLand }
            if let pick = landsInHand.first(where: { !cards[hand[$0]].entersTapped }) ?? landsInHand.first {
                let id = hand.remove(at: pick)
                let card = cards[id]
                sources.append(Source(units: card.production, ready: card.entersTapped ? turn + 1 : turn))
                battlefield.insert(id)
            }
            var pool = sources.filter { $0.ready <= turn }.flatMap(\.units)

            // Kombinace: obě karty po ruce (ruka, bojiště, zóna velitele) a mana na ty, které ještě nejsou venku.
            for combo in combos {
                let present = combo.allSatisfy { piece in
                    battlefield.contains(piece) || hand.contains(piece) || commandZone.contains(piece)
                }
                guard present else { continue }
                var cost = ManaCost()
                for piece in combo where !battlefield.contains(piece) {
                    let pieceCost = cards[piece].cost
                    cost.generic += pieceCost.generic + 2 * (casts[piece] ?? 0)
                    cost.colored += pieceCost.colored
                }
                if payment(for: cost, from: pool) != nil { return SimulatedRun(turn: turn, combo: true) }
            }

            // Kouzla: zdroje many napřed, pak od nejdražšího, dokud je co zaplatit.
            var cast = true
            while cast {
                cast = false
                var candidates: [(card: Int, fromHand: Int?, cost: ManaCost)] = []
                for (position, card) in hand.enumerated() where !cards[card].isLand && !heldForCombo.contains(card) {
                    candidates.append((card, position, cards[card].cost))
                }
                for card in commandZone {
                    candidates.append((card, nil, cards[card].cost.adding(generic: 2 * (casts[card] ?? 0))))
                }
                candidates.sort { lhs, rhs in
                    let left = cards[lhs.card], right = cards[rhs.card]
                    let leftRamp = !left.production.isEmpty || left.rampLands > 0
                    let rightRamp = !right.production.isEmpty || right.rampLands > 0
                    if leftRamp != rightRamp { return leftRamp }
                    return lhs.cost.total > rhs.cost.total
                }
                for candidate in candidates {
                    guard let used = payment(for: candidate.cost, from: pool) else { continue }
                    let usedSet = Set(used)
                    pool = pool.indices.filter { !usedSet.contains($0) }.map { pool[$0] }
                    let card = cards[candidate.card]
                    if let position = candidate.fromHand {
                        hand.remove(at: position)
                    } else {
                        commandZone.removeAll { $0 == candidate.card }
                        casts[candidate.card, default: 0] += 1
                    }
                    if card.isPermanent { battlefield.insert(candidate.card) }
                    if !card.production.isEmpty {
                        let ready = card.isCreature && !card.haste ? turn + 1 : turn
                        sources.append(Source(units: card.production, ready: ready))
                        if ready == turn { pool += card.production }
                    }
                    if card.rampLands > 0 {
                        let units: [ManaUnit] = [identityUnit]
                        for _ in 0..<card.rampLands { sources.append(Source(units: units, ready: turn + 1)) }
                    }
                    if card.isCreature && card.power > 0 {
                        attackers.append(Attacker(
                            power: card.power, ready: card.haste ? turn : turn + 1,
                            commander: candidate.fromHand == nil
                        ))
                    }
                    for _ in 0..<card.draws where !deck.isEmpty { hand.append(deck.removeFirst()) }
                    damage += Double(3 * card.drain)
                    cast = true
                    break
                }
            }

            // Útok: velitel se počítá i do 21 commander damage (jeden soupeř padne dřív).
            for attacker in attackers where attacker.ready <= turn {
                damage += Double(attacker.power) * (attacker.commander ? 40.0 / 21.0 : 1)
            }
            if damage >= tableDamage { return SimulatedRun(turn: turn, combo: false) }
        }
        return SimulatedRun(turn: lastTurn + 1, combo: false)
    }

}
