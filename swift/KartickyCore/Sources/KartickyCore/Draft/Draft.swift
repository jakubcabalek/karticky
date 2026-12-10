import Foundation

// Draft simulátor: osm hráčů u stolu (ty a sedm botů), tři boostery na hráče, z každého
// balíčku si vezmeš kartu a zbytek pošleš sousedovi (1. a 3. booster doleva, 2. doprava).
// Na konci postavíš z vybraných karet balíček na 40 karet. Data o kartách jsou ze Scryfallu;
// tady je jen čistá logika (náhoda jako parametr, ať jde testovat).

// MARK: - Edice

/// Edice, kterou jde draftovat (ze Scryfallu `/sets`).
public struct DraftableSet: Hashable, Sendable, Identifiable, Codable {
    public let code: String
    public let name: String
    /// „2026-11-14“.
    public let releasedAt: String
    public let cardCount: Int
    public var id: String { code }

    public init(code: String, name: String, releasedAt: String, cardCount: Int) {
        self.code = code
        self.name = name
        self.releasedAt = releasedAt
        self.cardCount = cardCount
    }
}

/// Odpověď `/sets` → edice s boostery, které už vyšly (nejnovější první). Bez digitálních
/// edic, dárkových sad, Commander balíčků a malých doplňků. `today` jako „2026-12-09“.
public func draftableSets(_ raw: JSONValue, today: String) -> [DraftableSet] {
    let types: Set<String> = ["expansion", "core", "draft_innovation", "masters"]
    let sets = (raw.objectValue?["data"]?.arrayValue ?? raw.arrayValue ?? []).compactMap { value -> DraftableSet? in
        guard let set = value.objectValue,
              let code = set["code"]?.stringValue, let name = set["name"]?.stringValue,
              let type = set["set_type"]?.stringValue, types.contains(type),
              let released = set["released_at"]?.stringValue, released <= today,
              set["digital"] != .bool(true)
        else { return nil }
        let count = Int(set["card_count"]?.numberValue ?? 0)
        guard count >= 100 else { return nil }
        return DraftableSet(code: code, name: name, releasedAt: released, cardCount: count)
    }
    return sets.sorted { $0.releasedAt == $1.releasedAt ? $0.name < $1.name : $0.releasedAt > $1.releasedAt }
}

/// Barvy many v pořadí WUBRG.
public let manaOrder = ["W", "U", "B", "R", "G"]

/// Základní země podle barvy.
public let basicLandNames = ["W": "Plains", "U": "Island", "B": "Swamp", "R": "Mountain", "G": "Forest"]

/// Karty edice rozdělené podle vzácnosti, připravené na otevírání boosterů.
public struct DraftPool: Sendable, Codable {
    public let code: String
    public let name: String
    public let commons: [CardPrinting]
    public let uncommons: [CardPrinting]
    public let rares: [CardPrinting]
    public let mythics: [CardPrinting]
    /// Základní země podle barvy („W“ → Plains), pro stavbu balíčku.
    public let basics: [String: CardPrinting]
    /// Oblíbenost karty 0…1 (1 = nejhranější), podle pořadí EDHREC ze Scryfallu.
    private let popularity: [String: Double]

    /// `cards` ve stejném pořadí, jak je vrátil Scryfall s `order=edhrec` (nejoblíbenější první).
    /// Základní země jdou stranou, do boosterů se nedávají.
    public init(code: String, name: String, cards: [CardPrinting], basics extraBasics: [CardPrinting] = []) {
        self.code = code
        self.name = name
        var seen = Set<String>()
        var unique: [CardPrinting] = []
        var basics: [String: CardPrinting] = [:]
        for card in cards where !isBasicLand(card) && seen.insert(card.identity).inserted {
            unique.append(card)
        }
        for card in cards + extraBasics where isBasicLand(card) {
            if let color = basicLandNames.first(where: { $0.value == card.name })?.key, basics[color] == nil {
                basics[color] = card
            }
        }
        var popularity: [String: Double] = [:]
        for (index, card) in unique.enumerated() {
            popularity[card.id] = unique.count > 1 ? 1 - Double(index) / Double(unique.count - 1) : 1
        }
        commons = unique.filter { $0.rarity == "common" }
        uncommons = unique.filter { $0.rarity == "uncommon" }
        rares = unique.filter { $0.rarity == "rare" }
        mythics = unique.filter { $0.rarity == "mythic" }
        self.basics = basics
        self.popularity = popularity
    }

    /// Na booster je potřeba aspoň 10 obyčejných, 3 neobvyklé a jedna vzácná.
    public var canDraft: Bool { commons.count >= 10 && uncommons.count >= 3 && !(rares.isEmpty && mythics.isEmpty) }

    /// Jak dobrá je karta pro draft (vyšší = lepší): vzácnost, oblíbenost, odstranění soupeřových
    /// bytostí a bytosti samotné (v limitu se hraje hlavně bytostmi).
    public func score(_ card: CardPrinting) -> Double {
        let rarity: Double = switch card.rarity {
        case "mythic": 2.8
        case "rare": 2.4
        case "uncommon": 1.6
        default: 1.0
        }
        var score = rarity + 2.5 * (popularity[card.id] ?? 0.3)
        let text = (card.oracleText ?? "").lowercased()
        if isRemoval(text) { score += 0.9 }
        let type = card.typeLine.components(separatedBy: " // ")[0]
        if type.contains("Creature") { score += 0.3 }
        if type.contains("Land") { score -= 0.6 }
        if card.colors.count >= 3 { score -= 0.4 }
        return score
    }
}

func isBasicLand(_ card: CardPrinting) -> Bool {
    card.typeLine.hasPrefix("Basic") && card.typeLine.contains("Land")
}

/// Odstranění: zničí, vyhostí, dá zranění, zmenší nebo pošle zpět kartu soupeře.
func isRemoval(_ text: String) -> Bool {
    let phrases = [
        "destroy target", "exile target", "damage to target", "damage to any target", "damage to each creature",
        "fights target", "fight target", "target creature gets -", "target creature an opponent controls gets -",
        "destroy all", "exile all", "return target creature to its owner's hand", "tap target creature. it doesn't untap",
        "can't attack or block"
    ]
    return phrases.contains { text.contains($0) }
}

// MARK: - Booster

/// Karta v draftu. `id` je jedinečné v celém draftu (stejná karta ve dvou boosterech má dvě id).
public struct DraftCard: Identifiable, Hashable, Sendable, Codable {
    public let id: Int
    public let card: CardPrinting

    public init(id: Int, card: CardPrinting) {
        self.id = id
        self.card = card
    }
}

/// Jeden booster: vzácná (každá osmá je mýtická), 3 neobvyklé, 10 obyčejných, bez opakování.
public func openBooster<G: RandomNumberGenerator>(_ pool: DraftPool, using generator: inout G) -> [CardPrinting] {
    var pack: [CardPrinting] = []
    let mythic = !pool.mythics.isEmpty && (pool.rares.isEmpty || Int.random(in: 0..<8, using: &generator) == 0)
    if let rare = (mythic ? pool.mythics : pool.rares).randomElement(using: &generator) { pack.append(rare) }
    pack += pool.uncommons.shuffled(using: &generator).prefix(3)
    pack += pool.commons.shuffled(using: &generator).prefix(10)
    return pack
}

// MARK: - Boti

/// Barvy, ke kterým se hráč s těmito kartami kloní (nejsilnější první, nejvýš dvě).
public func leaningColors(_ picked: [CardPrinting], pool: DraftPool) -> [String] {
    var weight: [String: Double] = [:]
    for card in picked where !card.colors.isEmpty {
        let share = pool.score(card) / Double(card.colors.count)
        for color in card.colors { weight[color, default: 0] += share }
    }
    return manaOrder.filter { (weight[$0] ?? 0) > 0 }
        .sorted { (weight[$0] ?? 0) > (weight[$1] ?? 0) }
        .prefix(2).map { $0 }
}

/// Co bot ví o stolu: k jakým barvám ho táhne povaha a které barvy k němu tečou
/// (silné karty, které mu sousedé nechali). Obojí se přičítá k barvám, ke kterým se kloní.
public struct BotTable: Hashable, Sendable, Codable {
    /// Oblíbené barvy bota (0…0,4 na barvu), aby boti nebyli všichni stejní.
    public var bias: [String: Double]
    /// Síla karet v každé barvě, které bot viděl v balíčcích (signál, co je otevřené).
    public var seen: [String: Double]

    public init(bias: [String: Double] = [:], seen: [String: Double] = [:]) {
        self.bias = bias
        self.seen = seen
    }
}

/// Barvy, ke kterým se bot kloní: vybrané karty, k tomu trochu signálu ze stolu a povahy.
func botColors(_ picked: [CardPrinting], pool: DraftPool, table: BotTable) -> Set<String> {
    var weight: [String: Double] = [:]
    for card in picked where !card.colors.isEmpty {
        let share = pool.score(card) / Double(card.colors.count)
        for color in card.colors { weight[color, default: 0] += share }
    }
    for color in manaOrder {
        weight[color, default: 0] += 0.08 * (table.seen[color] ?? 0) + 2 * (table.bias[color] ?? 0)
    }
    return Set(manaOrder.filter { (weight[$0] ?? 0) > 0 }.sorted { (weight[$0] ?? 0) > (weight[$1] ?? 0) }.prefix(2))
}

/// Kterou kartu z balíčku vezme bot (index v `pack`). Nejdřív bere nejlepší kartu, po pár
/// výběrech se drží svých dvou barev, hlídá si křivku many (karty za 2, ne moc drahých)
/// a dost bytostí. `noise` (0…1 pro každou kartu) dělá boty různé.
public func botPick(
    _ pack: [CardPrinting], picked: [CardPrinting], pool: DraftPool, noise: [Double] = [], table: BotTable = BotTable()
) -> Int {
    guard !pack.isEmpty else { return 0 }
    let colors = botColors(picked, pool: pool, table: table)
    let commitment = min(Double(picked.count), 20) / 20
    let onColor = picked.filter { $0.colors.isEmpty || Set($0.colors).isSubset(of: colors) }
    let creatures = onColor.filter { frontTypeLine($0).contains("Creature") }.count
    let twoDrops = onColor.filter { ($0.cmc ?? 0) <= 2 && !frontTypeLine($0).contains("Land") }.count
    let expensive = onColor.filter { ($0.cmc ?? 0) >= 6 }.count
    var best = 0
    var bestScore = -Double.infinity
    for (index, card) in pack.enumerated() {
        var score = pool.score(card)
        if picked.count >= 4, !card.colors.isEmpty {
            if Set(card.colors).isSubset(of: colors) {
                score *= 1 + 0.4 * commitment
            } else if card.colors.contains(where: { colors.contains($0) }) {
                score *= 1 - 0.2 * commitment
            } else {
                score *= 1 - 0.5 * commitment
            }
        }
        // Druhá půlka draftu: doplnit, co balíčku chybí.
        if picked.count >= 14 {
            let cmc = card.cmc ?? 0
            let type = frontTypeLine(card)
            if type.contains("Creature"), Double(creatures) < Double(picked.count) * 0.45 { score += 0.4 }
            if cmc <= 2, !type.contains("Land"), twoDrops < 5 { score += 0.25 }
            if cmc >= 6, expensive >= 2 { score -= 0.5 }
        }
        score += 0.3 * (index < noise.count ? noise[index] : 0)
        if score > bestScore {
            best = index
            bestScore = score
        }
    }
    return best
}

func frontTypeLine(_ card: CardPrinting) -> String {
    card.typeLine.components(separatedBy: " // ")[0]
}

/// Jeden tvůj výběr pro rozbor po draftu: co sis vzal a co by na tvém místě vzal bot.
public struct DraftPickRecord: Hashable, Sendable, Codable {
    public let round: Int
    public let pick: Int
    public let taken: DraftCard
    /// Karta, kterou by vybral bot se stejnými kartami jako ty (bez náhody).
    public let suggested: DraftCard

    public var followedAdvice: Bool { taken.id == suggested.id }
}

// MARK: - Draft

/// Celý draft u stolu. Hráč sedí na místě 0, boti na 1…7. Doleva = k místu s vyšším číslem.
public struct Draft: Sendable, Codable {
    public static let seats = 8
    public static let rounds = 3

    public let pool: DraftPool
    /// Booster 0, 1, 2.
    public private(set) var round = 0
    /// Výběr v aktuálním boosteru, od 0.
    public private(set) var pick = 0
    /// Balíček, který leží před každým hráčem.
    public private(set) var packs: [[DraftCard]] = []
    /// Co si každý hráč vybral, v pořadí výběru.
    public private(set) var picks: [[DraftCard]] = Array(repeating: [], count: Draft.seats)
    public private(set) var isFinished = false
    /// Tvoje výběry s doporučením bota (pro rozbor po draftu).
    public private(set) var log: [DraftPickRecord] = []
    /// Povaha a signály botů (místo 0 = ty, jen signál).
    public private(set) var tables: [BotTable] = Array(repeating: BotTable(), count: Draft.seats)
    private var nextId = 0

    public init<G: RandomNumberGenerator>(pool: DraftPool, using generator: inout G) {
        self.pool = pool
        for seat in 1..<Draft.seats {
            // Každý bot má jednu oblíbenou barvu, ať se u stolu nepřetahují všichni o totéž.
            if let color = manaOrder.randomElement(using: &generator) {
                tables[seat].bias[color] = Double.random(in: 0.1...0.4, using: &generator)
            }
        }
        openRound(using: &generator)
    }

    /// Balíček před tebou.
    public var currentPack: [DraftCard] { isFinished ? [] : packs[0] }
    /// Tvoje karty.
    public var myPicks: [DraftCard] { picks[0] }
    /// 1. a 3. booster jde doleva, 2. doprava.
    public var passesLeft: Bool { round % 2 == 0 }
    /// Kolik karet je v jednom boosteru (podle první otevřené edice).
    public private(set) var packSize = 0

    /// Vezmeš kartu z balíčku před sebou; boti si vyberou taky a balíčky jdou dál.
    /// Neznámá karta (nebo konec draftu) nic neudělá a vrátí `false`.
    @discardableResult
    public mutating func take<G: RandomNumberGenerator>(_ cardId: Int, using generator: inout G) -> Bool {
        guard !isFinished, let index = packs[0].firstIndex(where: { $0.id == cardId }) else { return false }
        let advice = suggestedPick
        let taken = packs[0].remove(at: index)
        if let advice { log.append(DraftPickRecord(round: round, pick: pick, taken: taken, suggested: advice)) }
        picks[0].append(taken)
        for seat in 1..<Draft.seats where !packs[seat].isEmpty {
            let pack = packs[seat]
            let noise = pack.map { _ in Double.random(in: 0...1, using: &generator) }
            let choice = botPick(pack.map(\.card), picked: picks[seat].map(\.card), pool: pool, noise: noise, table: tables[seat])
            picks[seat].append(packs[seat].remove(at: choice))
        }
        // Co zůstalo v balíčcích, uvidí soused: silné karty v barvě = signál, že je otevřená.
        for seat in 0..<Draft.seats {
            let next = (seat + (passesLeft ? 1 : Draft.seats - 1)) % Draft.seats
            for card in packs[seat] where card.card.colors.count == 1 {
                let strength = max(0, pool.score(card.card) - 2.5)
                if strength > 0 { tables[next].seen[card.card.colors[0], default: 0] += strength }
            }
        }
        pass()
        pick += 1
        if packs.allSatisfy(\.isEmpty) {
            round += 1
            pick = 0
            if round >= Draft.rounds {
                isFinished = true
            } else {
                openRound(using: &generator)
            }
        }
        return true
    }

    @discardableResult
    public mutating func take(_ cardId: Int) -> Bool {
        var generator = SystemRandomNumberGenerator()
        return take(cardId, using: &generator)
    }

    /// Kartu, kterou by na tvém místě vzal bot (rada „Poradit“).
    public var suggestedPick: DraftCard? {
        let pack = currentPack
        guard !pack.isEmpty else { return nil }
        return pack[botPick(pack.map(\.card), picked: myPicks.map(\.card), pool: pool, table: tables[0])]
    }

    /// Barvy, které hrají boti (místa 1…7), pro shrnutí na konci.
    public var botColors: [[String]] { picks.dropFirst().map { leaningColors($0.map(\.card), pool: pool) } }

    private mutating func pass() {
        let step = passesLeft ? 1 : Draft.seats - 1
        var passed = packs
        for seat in 0..<Draft.seats { passed[(seat + step) % Draft.seats] = packs[seat] }
        packs = passed
    }

    private mutating func openRound<G: RandomNumberGenerator>(using generator: inout G) {
        packs = (0..<Draft.seats).map { _ in
            openBooster(pool, using: &generator).map { card in
                defer { nextId += 1 }
                return DraftCard(id: nextId, card: card)
            }
        }
        if round == 0 { packSize = packs[0].count }
    }
}

// MARK: - Balíček z draftu

/// Balíček na 40 karet: karty z draftu a základní země podle barvy.
public struct DraftDeck: Hashable, Sendable, Codable {
    /// Id karet z draftu, které jsou v balíčku (zbytek je sideboard).
    public var main: Set<Int>
    /// Základní země („W“ → 7).
    public var lands: [String: Int]

    public init(main: Set<Int> = [], lands: [String: Int] = [:]) {
        self.main = main
        self.lands = lands
    }

    public var landCount: Int { lands.values.reduce(0, +) }
}

/// Kolik je v ceně karet symbolů každé barvy (hybridní symbol se počítá oběma barvám).
public func colorPips(_ cards: [CardPrinting]) -> [String: Int] {
    var pips: [String: Int] = [:]
    for card in cards {
        var rest = Substring(card.manaCost)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            let symbol = rest[rest.index(after: open)..<close].uppercased()
            rest = rest[rest.index(after: close)...]
            for part in symbol.split(separator: "/") where manaOrder.contains(String(part)) {
                pips[String(part), default: 0] += 1
            }
        }
    }
    return pips
}

/// Rozdělí `total` základních zemí podle symbolů many v balíčku (největší zbytek), aspoň
/// 3 na každou použitou barvu. Bez barev nic.
public func basicLandSplit(_ cards: [CardPrinting], total: Int) -> [String: Int] {
    let pips = colorPips(cards).filter { $0.value > 0 }
    let colors = manaOrder.filter { pips[$0] != nil }
    guard total > 0, !colors.isEmpty else { return [:] }
    let sum = Double(pips.values.reduce(0, +))
    var result: [String: Int] = [:]
    var remainders: [(String, Double)] = []
    for color in colors {
        let exact = Double(total) * Double(pips[color] ?? 0) / sum
        result[color] = Int(exact)
        remainders.append((color, exact - Double(Int(exact))))
    }
    var left = total - result.values.reduce(0, +)
    // Stabilní řazení podle zbytku (při shodě WUBRG, `colors` už v tom pořadí jsou).
    let byRemainder = remainders.enumerated().sorted { $0.element.1 == $1.element.1 ? $0.offset < $1.offset : $0.element.1 > $1.element.1 }
    for (color, _) in byRemainder.map(\.element) where left > 0 {
        result[color, default: 0] += 1
        left -= 1
    }
    // Aspoň 3 zdroje každé barvy: vezmou se z nejpočetnější.
    let floor = min(3, total / colors.count)
    for color in colors where (result[color] ?? 0) < floor {
        while (result[color] ?? 0) < floor, let richest = colors.max(by: { (result[$0] ?? 0) < (result[$1] ?? 0) }),
              (result[richest] ?? 0) > floor {
            result[richest, default: 0] -= 1
            result[color, default: 0] += 1
        }
    }
    return result
}

/// Navrhne balíček z tvých karet: najde nejsilnější dvojici barev, vezme 23 nejlepších karet
/// v těch barvách (a bezbarvých), aspoň 13 bytostí, když jsou, a doplní 17 zemí.
public func suggestDeck(_ cards: [DraftCard], pool: DraftPool) -> DraftDeck {
    let spellsWanted = 23
    let landsWanted = 17
    func fits(_ card: CardPrinting, _ pair: Set<String>) -> Bool {
        let colors = card.colors.isEmpty && card.typeLine.contains("Land") ? card.colorIdentity : card.colors
        return Set(colors).isSubset(of: pair)
    }
    let ranked = cards.sorted { pool.score($0.card) > pool.score($1.card) }
    var pairs: [Set<String>] = []
    for (index, first) in manaOrder.enumerated() {
        for second in manaOrder[(index + 1)...] { pairs.append([first, second]) }
    }
    func pick(_ pair: Set<String>) -> [DraftCard] {
        let playable = ranked.filter { fits($0.card, pair) && !$0.card.typeLine.contains("Land") }
        let creatures = playable.filter { $0.card.typeLine.contains("Creature") }
        var chosen = Array(creatures.prefix(13))
        for card in playable where chosen.count < spellsWanted && !chosen.contains(card) { chosen.append(card) }
        return chosen
    }
    let best = pairs.max { lhs, rhs in
        let left = pick(lhs).reduce(0) { $0 + pool.score($1.card) }
        let right = pick(rhs).reduce(0) { $0 + pool.score($1.card) }
        return left < right
    } ?? []
    var main = pick(best)
    // Slabý pool: doplnit nejlepšími zbylými kartami, ať je balíček celý.
    for card in ranked where main.count < spellsWanted && !main.contains(card) && !card.card.typeLine.contains("Land") {
        main.append(card)
    }
    // Nebasické země v barvách balíčku (nejvýš 2) nahradí základní.
    let utilityLands = ranked.filter { $0.card.typeLine.contains("Land") && fits($0.card, best) }.prefix(2)
    main += utilityLands
    let basics = basicLandSplit(main.map(\.card), total: landsWanted - utilityLands.count)
    return DraftDeck(main: Set(main.map(\.id)), lands: basics)
}
