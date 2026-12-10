import Foundation

// „Jak se dvě karty potkají“: tvoje karta a soupeřova karta, česky co se stane, když se střetnou.
// Bez AI a bez sítě: z anglického Oracle textu, klíčových slov, barev a síly/odolnosti obou karet
// poznáme typické střety (odstranění × ochrana, protikouzlo × nezrušitelné, boj, zásobník,
// náhradní efekty …) a ke každému napíšeme výsledek s číslem pravidla. Co nepoznáme, neříkáme:
// v aplikaci jsou pod tím oficiální upřesnění (rulings) obou karet ze Scryfallu.

public struct InteractionNote: Hashable, Sendable {
    public enum Kind: Int, Sendable, Comparable {
        /// Co se stane, když jedna karta působí na druhou (odstranění, protikouzlo …).
        case outcome
        /// Souboj dvou tvorů.
        case combat
        /// Kdo může kdy hrát a odpovídat (zásobník).
        case timing
        /// Obecné pravidlo, které se u dvojice uplatní (vrstvy, náhradní efekty, APNAP).
        case rule

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var kind: Kind
    public var title: String
    public var text: String
    /// Číslo pravidla (Comprehensive Rules), jestli k poznámce nějaké patří.
    public var rule: String?
    /// Anglická slova, podle kterých se vyberou související upřesnění (rulings).
    public var topics: [String]

    public init(kind: Kind, title: String, text: String, rule: String? = nil, topics: [String] = []) {
        self.kind = kind
        self.title = title
        self.text = text
        self.rule = rule
        self.topics = topics
    }
}

public struct CardInteraction: Hashable, Sendable {
    public var notes: [InteractionNote]

    /// Žádná přímá interakce: jen obecné poznámky o načasování (nebo nic).
    public var isDirect: Bool { notes.contains { $0.kind == .outcome || $0.kind == .combat } }

    /// Slova pro výběr upřesnění (rulings), bez opakování.
    public var topics: [String] {
        notes.flatMap(\.topics).reduce(into: [String]()) { result, topic in
            if !result.contains(topic) { result.append(topic) }
        }
    }
}

/// Jak se vyhodnotí tvoje karta `mine` a soupeřova karta `theirs`, když se potkají.
public func explainInteraction(mine: CardPrinting, theirs: CardPrinting) -> CardInteraction {
    let me = InteractionCard(mine, owner: .mine)
    let them = InteractionCard(theirs, owner: .theirs)
    var notes: [InteractionNote] = []
    notes += effectNotes(from: me, on: them)
    notes += effectNotes(from: them, on: me)
    notes += pairNotes(me, them)
    notes += combatNotes(me, them)
    notes += timingNotes(me, them)
    var seen = Set<String>()
    let unique = notes.filter { seen.insert($0.title + $0.text).inserted }
    let ordered = unique.enumerated()
        .sorted { $0.element.kind != $1.element.kind ? $0.element.kind < $1.element.kind : $0.offset < $1.offset }
        .map(\.element)
    return CardInteraction(notes: ordered)
}

/// Upřesnění (rulings), která se týkají dané interakce: zmiňují některé z jejích témat
/// nebo jméno druhé karty. Nejstarší první, jako v detailu karty.
public func relevantRulings(_ rulings: [CardRuling], interaction: CardInteraction, otherName: String) -> [CardRuling] {
    let topics = interaction.topics.map { $0.lowercased() }
    let other = otherName.lowercased()
    return rulings.filter { ruling in
        let text = ruling.text.lowercased()
        if !other.isEmpty, text.contains(other) { return true }
        return topics.contains { containsWord($0, in: text) }
    }
}

// MARK: - Karta pro rozbor

enum InteractionOwner { case mine, theirs }

struct InteractionCard {
    let owner: InteractionOwner
    let name: String
    let typeLine: String
    let types: Set<String>
    /// Oracle text malými písmeny, jméno karty jako „~“, bez textu v závorkách.
    let text: String
    let keywords: Set<String>
    let power: Int?
    let toughness: Int?
    let powerText: String?
    let toughnessText: String?
    let colors: Set<String>
    let manaValue: Int?

    init(_ card: CardPrinting, owner: InteractionOwner) {
        self.owner = owner
        name = card.name
        typeLine = card.typeLine
        let front = (card.typeLine.components(separatedBy: " // ").first ?? card.typeLine)
        let main = front.components(separatedBy: " — ").first ?? front
        types = Set(main.lowercased().split(separator: " ").map(String.init))
        text = normalizedOracle(card.oracleText ?? "", name: card.name)
        var words = Set(card.keywords.map { $0.lowercased() })
        for line in text.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }
            for part in parts {
                if let known = knownKeywords.first(where: { part == $0 || part.hasPrefix($0 + " ") }) { words.insert(known) }
            }
        }
        // Stejný účinek jinými slovy: „~ can't be the target of spells or abilities your opponents control“ = hexproof,
        // „creatures you control have hexproof“ platí i pro kartu samotnou.
        let selfText = text
        if firstGroups("~ can't be the target of spells or abilities your opponents control", in: selfText) != nil {
            words.insert("hexproof")
        } else if firstGroups("~ can't be the target of spells or abilities", in: selfText) != nil {
            words.insert("shroud")
        }
        let ownTypes = types
        for line in selfText.components(separatedBy: "\n") {
            guard let groups = firstGroups("^(creatures|permanents|artifacts|enchantments|lands) you control (?:have|gain) ([a-z, ]+)", in: line)
            else { continue }
            let kind = String(groups[1].dropLast())
            guard kind == "permanent" ? !ownTypes.contains("instant") && !ownTypes.contains("sorcery") : ownTypes.contains(kind) else { continue }
            for known in knownKeywords where groups[2].contains(known) { words.insert(known) }
        }
        keywords = words
        powerText = card.power
        toughnessText = card.toughness
        power = card.power.flatMap { Int($0) }
        toughness = card.toughness.flatMap { Int($0) }
        colors = Set(card.colors)
        manaValue = card.cmc.map { Int($0) }
    }

    var label: String { owner == .mine ? "tvoje karta \(name)" : "soupeřova karta \(name)" }
    var labelCapitalized: String { owner == .mine ? "Tvoje karta \(name)" : "Soupeřova karta \(name)" }

    func has(_ keyword: String) -> Bool { keywords.contains(keyword) }
    func says(_ pattern: String) -> Bool { firstGroups(pattern, in: text) != nil }

    var isCreature: Bool { types.contains("creature") }
    var isLand: Bool { types.contains("land") }
    var isInstantOrSorcery: Bool { types.contains("instant") || types.contains("sorcery") }
    var isPermanent: Bool { !isInstantOrSorcery }
    var isInstantSpeed: Bool { types.contains("instant") || has("flash") }
    var isLegendary: Bool { typeLine.lowercased().contains("legendary") }

    var diesTrigger: Bool { says("(when|whenever) ~ (dies|is put into a graveyard from the battlefield)") }
    var entersTrigger: Bool { says("(when|whenever) ~ enters") }
    var castTrigger: Bool { says("when you cast (~|this spell)") }
    var regenerates: Bool { says("regenerate ~") }
    var cantBeCountered: Bool { says("(~|this spell) can't be countered") }
    /// „Spells and abilities your opponents control can't cause you to sacrifice permanents“ (Sigarda, Host of Herons).
    var refusesOpponentSacrifice: Bool {
        says("your opponents control can't cause you to sacrifice") || says("~ can't be sacrificed")
    }
    /// „You can't lose the game“ (Platinum Angel).
    var cantLose: Bool { says("you can't lose the game") }
    /// „Your opponents can't win the game“.
    var opponentsCantWin: Bool { says("your opponents can't win the game") }
    /// „Your opponents can't cast spells during your turn“ (Grand Abolisher, Dosan …).
    var silencesOpponentsOnOwnTurn: Bool { says("during your turn, your opponents can't cast spells|your opponents can't cast spells[^.]*during your turn") }
    /// „Your opponents can't search libraries“ / „players can't search libraries“.
    var stopsSearch: Bool { says("(your opponents|players) can't search libraries") }
    /// „Prevent all damage that would be dealt to ~“.
    var preventsDamageToSelf: Bool { says("prevent all (combat )?damage that would be dealt to ~|damage that would be dealt to ~ is prevented") }
    var winsOrMakesLose: Bool { says("you win the game|(target player|that player|each opponent|target opponent) loses the game") }
    var searchesLibrary: Bool { says("search (your|target player's|their|its owner's) library") }
    var hasTriggers: Bool { says("(^|\\n)(when|whenever|at the beginning)") }
    var hasReplacement: Bool { says(" instead|enters with|as ~ enters|enters tapped") }

    /// Aktivované schopnosti mimo manové („{T}: Add {G}.“ se nepočítá).
    var activatedAbilities: [String] {
        text.components(separatedBy: "\n").filter { line in
            guard let colon = line.range(of: ": ") else { return false }
            let cost = line[..<colon.lowerBound]
            guard !cost.contains("—"), !cost.contains(" when"), !cost.hasPrefix("when"), !cost.hasPrefix("whenever") else { return false }
            let effect = line[colon.upperBound...]
            return !effect.hasPrefix("add {") && !effect.hasPrefix("add one mana")
        }
    }

    /// Stálé efekty, které mění jiné objekty (síla, schopnosti, typy).
    var changesOthers: Bool {
        text.components(separatedBy: "\n").contains { line in
            guard !line.hasPrefix("when"), !line.hasPrefix("at the beginning"), !line.contains(": ") else { return false }
            return firstGroups(
                "(creatures|permanents|lands|artifacts|enchanted creature|equipped creature|each creature)[^.]*\\b(get|gets|have|has|gain|lose|loses|are|is)\\b",
                in: line
            ) != nil || line.contains("lose all abilities")
        }
    }

    var usesGraveyard: Bool {
        let graveyardKeywords = ["flashback", "unearth", "escape", "embalm", "eternalize", "disturb", "jump-start", "retrace",
                                 "aftermath", "encore", "scavenge", "dredge", "undying", "persist"]
        return graveyardKeywords.contains { has($0) } || says("from your graveyard")
    }

    /// „protection from red and from white“ → ["red", "white"].
    var protections: [String] {
        guard let groups = firstGroups("protection from ([a-z ,]+)", in: text) else { return [] }
        return groups[1]
            .replacingOccurrences(of: " and from ", with: ",")
            .replacingOccurrences(of: ", and ", with: ",")
            .replacingOccurrences(of: " and ", with: ",")
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "from ", with: "") }
            .filter { !$0.isEmpty }
    }

    var hexproofFrom: String? { firstGroups("hexproof from ([a-z]+)", in: text)?[1] }

    var wardCost: String? {
        guard has("ward") else { return nil }
        if let groups = firstGroups("ward[ —–-]*((\\{[^}]+\\})+)", in: text) { return groups[1].uppercased() }
        if let groups = firstGroups("ward—([^\\n.]+)", in: text) { return groups[1] }
        return ""
    }

    /// Chrání ochrana této karty před zdrojem `source`?
    func isProtected(from source: InteractionCard) -> Bool {
        protections.contains { quality in
            switch quality {
            case "everything": return true
            case "all colors", "each color": return !source.colors.isEmpty
            case "monocolored": return source.colors.count == 1
            case "multicolored": return source.colors.count > 1
            case "colorless": return source.colors.isEmpty
            default:
                if let color = colorCode[quality] { return source.colors.contains(color) }
                let singular = quality.hasSuffix("s") ? String(quality.dropLast()) : quality
                return source.types.contains(singular)
            }
        }
    }

    func describesPT() -> String {
        guard let powerText, let toughnessText else { return name }
        return "\(name) (\(powerText)/\(toughnessText))"
    }
}

private let knownKeywords = [
    "flying", "reach", "deathtouch", "lifelink", "first strike", "double strike", "trample", "vigilance", "haste",
    "hexproof", "shroud", "indestructible", "menace", "defender", "flash", "ward", "protection", "infect", "wither",
    "split second", "undying", "persist", "fear", "intimidate", "shadow"
]

private let colorCode = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"]

/// Oracle text pro rozbor: malá písmena, jméno karty (i krátké jméno legendy) a „this creature“ jako „~“,
/// bez připomínek v závorkách.
func normalizedOracle(_ oracle: String, name: String) -> String {
    var result = oracle.replacingOccurrences(of: "’", with: "'")
    for face in name.components(separatedBy: " // ") where !face.isEmpty {
        result = result.replacingOccurrences(of: face, with: "~")
        if let comma = face.firstIndex(of: ","), face.distance(from: face.startIndex, to: comma) > 2 {
            result = result.replacingOccurrences(of: String(face[..<comma]), with: "~")
        }
    }
    result = result.lowercased()
    result = replacing("\\([^)]*\\)", in: result, with: "")
    result = replacing(
        "\\bthis (creature|spell|permanent|artifact|enchantment|land|planeswalker|card|battle|vehicle|equipment|aura)\\b",
        in: result, with: "~"
    )
    return result
        .components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .joined(separator: "\n")
}

// MARK: - Efekty jedné karty na druhou

enum EffectKind: Equatable {
    case destroy, exile, damage(Int?), shrink(Int?), minusCounters(Int?), bounce, edict, counterSpell, counterAbility,
         steal, fight, loseAbilities
}

struct CardEffect {
    var kind: EffectKind
    /// Na co efekt míří („target creature an opponent controls“, „each creature“ …).
    var descriptor: String
    var targeted: Bool
    var sentence: String
}

private let targetWords = "(?:up to (?:one|two|three|x) )?(?:another )?target"

/// Efekty z textu karty, které můžou zasáhnout jinou kartu.
func cardEffects(_ card: InteractionCard) -> [CardEffect] {
    var effects: [CardEffect] = []
    let sentences = card.text
        .components(separatedBy: "\n")
        .flatMap { $0.components(separatedBy: ". ") }
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .")) }
        .filter { !$0.isEmpty }

    func add(_ kind: EffectKind, _ descriptor: String, _ sentence: String) {
        let targeted = descriptor.contains("target")
        effects.append(CardEffect(kind: kind, descriptor: descriptor, targeted: targeted, sentence: sentence))
    }

    for sentence in sentences {
        if let groups = firstGroups("destroy ((?:\(targetWords)|all|each) [^.;]*)", in: sentence) {
            add(.destroy, groups[1], sentence)
        }
        if let groups = firstGroups("exile ((?:\(targetWords)|all|each) [^.;]*)", in: sentence) {
            let what = groups[1]
            if !what.contains("graveyard"), !what.contains("card"), !what.contains("spell"), !what.contains("from ") {
                add(.exile, what, sentence)
            }
        }
        if let groups = firstGroups(
            "deals (\\d+|x|that much) damage to ((?:any (?:other )?target)|(?:\(targetWords)|each) [^.;,]*?)(?:$| and |,)",
            in: sentence
        ) {
            add(.damage(Int(groups[1])), groups[2], sentence)
        }
        if let groups = firstGroups(
            "((?:\(targetWords)|all|each|other) [^.;]*?|creatures [^.;]*?) gets? -(\\d+|x)/-(\\d+|x)", in: sentence
        ) {
            add(.shrink(Int(groups[3])), groups[1], sentence)
        }
        if let groups = firstGroups("put (a|one|two|three|four|five|six|x|\\d+) -1/-1 counters? on ((?:\(targetWords)|each) [^.;]*)", in: sentence) {
            add(.minusCounters(numberWord(groups[1])), groups[2], sentence)
        }
        if let groups = firstGroups("return ((?:\(targetWords)|all|each) [^.;]*?) to (?:its|their) owners?'?s? hands?", in: sentence) {
            add(.bounce, groups[1], sentence)
        }
        if let groups = firstGroups(
            "(each opponent|each player|target player|target opponent|that player|defending player) sacrifices? "
                + "(?:a|an|one|two|three|x|\\d+ )?\\s?([a-z, -]*?)(?: of their choice| they control|\\.|$|,)",
            in: sentence
        ) {
            add(.edict, groups[2], sentence)
        }
        if let groups = firstGroups("counter target ([^.;]*?spell)", in: sentence) {
            add(.counterSpell, groups[1], sentence)
        }
        if firstGroups("counter target (activated or triggered|activated|triggered)[^.;]*ability", in: sentence) != nil {
            add(.counterAbility, "ability", sentence)
        }
        if let groups = firstGroups("gain control of ((?:\(targetWords)) [^.;]*?)(?: until|$)", in: sentence) {
            add(.steal, groups[1], sentence)
        }
        if let groups = firstGroups("fights? ((?:\(targetWords)) [^.;]*)", in: sentence) {
            add(.fight, groups[1], sentence)
        } else if let groups = firstGroups("deals damage equal to its power to ((?:\(targetWords)) [^.;]*|any target)", in: sentence) {
            add(.fight, groups[1], sentence)
        }
        if let groups = firstGroups("((?:\(targetWords)|all|each|other) [^.;]*?|creatures [^.;]*?) loses? all abilities", in: sentence) {
            add(.loseAbilities, groups[1], sentence)
        }
    }
    return effects
}

private func numberWord(_ word: String) -> Int? {
    ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6][word] ?? Int(word)
}

enum Applies: Equatable {
    case yes, no
    /// Platí jen za podmínky (česky, např. „když útočí“).
    case maybe(String)
}

/// Zasáhne efekt s popisem `descriptor` (z karty jednoho hráče) kartu `card` druhého hráče?
func applies(_ descriptor: String, to card: InteractionCard) -> Applies {
    var text = " " + descriptor.lowercased() + " "
    if text.contains(" you control ") && !text.contains("don't") { return .no }
    var conditions: [String] = []
    for phrase in [" an opponent controls", " your opponents control", " you don't control", " defending player controls",
                   " target player controls", " that player controls", " until end of turn", " this turn"] {
        text = text.replacingOccurrences(of: phrase, with: " ")
    }
    if let groups = firstGroups(" with (power|toughness|mana value) (\\d+) or (less|greater)", in: text) {
        let limit = Int(groups[2]) ?? 0
        let value: Int? = switch groups[1] {
        case "power": card.power
        case "toughness": card.toughness
        default: card.manaValue
        }
        if let value {
            let fits = groups[3] == "less" ? value <= limit : value >= limit
            if !fits { return .no }
        } else {
            conditions.append("když splňuje „\(groups[0].trimmingCharacters(in: .whitespaces))“")
        }
        text = text.replacingOccurrences(of: groups[0], with: " ")
    }
    if let groups = firstGroups(" with (flying|deathtouch|trample|reach|lifelink|haste|vigilance|menace|defender)", in: text) {
        if !card.has(groups[1]) { return .no }
        text = text.replacingOccurrences(of: groups[0], with: " ")
    }
    for (word, czech) in [("attacking or blocking", "když útočí nebo blokuje"), ("attacking", "když útočí"), ("blocking", "když blokuje"),
                          ("untapped", "když je odtapnutá"), ("tapped", "když je tapnutá")] where text.contains(" \(word) ") {
        conditions.append(czech)
        text = text.replacingOccurrences(of: " \(word) ", with: " ")
    }
    if text.contains("any target") || text.contains("any other target") {
        let hit = card.isCreature || card.types.contains("planeswalker") || card.types.contains("battle")
        return hit ? result(conditions) : .no
    }
    text = text.replacingOccurrences(of: "target", with: " ")
    let alternatives = text
        .replacingOccurrences(of: ", or ", with: ",")
        .replacingOccurrences(of: " or ", with: ",")
        .replacingOccurrences(of: " and/", with: ",")
        .components(separatedBy: ",")
    var sawNoun = false
    for alternative in alternatives {
        switch alternativeMatches(alternative, card) {
        case .some(true): return result(conditions)
        case .some(false): sawNoun = true
        case .none: break
        }
    }
    return sawNoun ? .no : .maybe(conditions.first ?? "podle toho, na co přesně míří")
}

private func result(_ conditions: [String]) -> Applies {
    conditions.isEmpty ? .yes : .maybe(conditions.joined(separator: ", "))
}

/// `true`/`false` podle typu a barvy, `nil`, když v textu není žádné podstatné jméno typu.
private func alternativeMatches(_ alternative: String, _ card: InteractionCard) -> Bool? {
    let words = alternative.split(separator: " ").map(String.init)
    let typeNouns: Set = ["creature", "creatures", "artifact", "artifacts", "enchantment", "enchantments", "planeswalker",
                          "planeswalkers", "land", "lands", "battle", "battles", "instant", "sorcery", "permanent", "permanents",
                          "spell", "spells", "card", "cards", "player", "players", "opponent", "opponents", "ability", "abilities"]
    var noun = false
    var fits = true
    for raw in words {
        let word = raw.hasSuffix("s") && typeNouns.contains(raw) ? String(raw.dropLast()) : raw
        switch word {
        case "creature", "artifact", "enchantment", "planeswalker", "land", "battle", "instant", "sorcery":
            noun = true
            if !card.types.contains(word) { fits = false }
        case "permanent":
            noun = true
            if !card.isPermanent { fits = false }
        case "spell":
            noun = true
            if card.isLand { fits = false }
        case "card":
            noun = true
        case "player", "opponent", "abilitie", "ability":
            noun = true
            fits = false
        case "legendary":
            if !card.isLegendary { fits = false }
        case "token":
            fits = false
        case "colorless":
            if !card.colors.isEmpty { fits = false }
        case "multicolored":
            if card.colors.count < 2 { fits = false }
        case "monocolored":
            if card.colors.count != 1 { fits = false }
        default:
            if let color = colorCode[word], !card.colors.contains(color) { fits = false }
            if word.hasPrefix("non") {
                let negated = String(word.dropFirst(3))
                if card.types.contains(negated) { fits = false }
                if let color = colorCode[negated], card.colors.contains(color) { fits = false }
                if negated == "legendary", card.isLegendary { fits = false }
            }
        }
    }
    return noun ? fits : nil
}

/// Poznámky k tomu, co efekty karty `source` udělají s kartou `target` druhého hráče.
func effectNotes(from source: InteractionCard, on target: InteractionCard) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    for effect in cardEffects(source) {
        // Protikouzla míří na kouzlo na zásobníku; hexproof, shroud a ward chrání jen permanenty na bojišti (702.11, 702.18, 702.21).
        let hit: Applies
        switch effect.kind {
        case .counterSpell:
            hit = target.isLand ? .no : applies(effect.descriptor, to: target)
        case .counterAbility:
            hit = target.hasTriggers || !target.activatedAbilities.isEmpty ? .yes : .no
        default:
            hit = target.isPermanent ? applies(effect.descriptor, to: target) : .no
        }
        if hit == .no { continue }
        var condition = ""
        if case .maybe(let reason) = hit { condition = " (jen \(reason))" }
        // Zákazy na kartě samotné mají přednost před obecnými pravidly (101.2: „can't“ vyhrává nad „can“).
        if let guarded = staticGuardNote(effect, source, target) {
            notes.append(guarded)
            continue
        }
        if effect.targeted, effect.kind != .counterSpell, effect.kind != .counterAbility,
           let blocked = targetingNote(source, target, condition: condition) {
            notes.append(blocked)
            if blocked.kind == .outcome, blocked.topics.contains("can't be the target") { continue }
        } else if !effect.targeted, effect.kind != .counterSpell, effect.kind != .counterAbility, target.has("hexproof") || target.has("shroud") || target.has("ward") {
            notes.append(InteractionNote(
                kind: .outcome, title: "Necílí, takže ochrana nepomůže",
                text: "\(source.name) nic necílí (zasáhne všechno, co odpovídá popisu, nebo si vybírá hráč), "
                    + "proto \(target.name) nechrání hexproof, shroud ani ward.",
                rule: "115", topics: ["target", "hexproof", "shroud", "ward"]
            ))
        }
        notes += kindNotes(effect, source, target, condition: condition)
    }
    return notes
}

/// Zákaz na zasažené kartě, který efekt úplně zastaví, nebo `nil`.
private func staticGuardNote(_ effect: CardEffect, _ source: InteractionCard, _ target: InteractionCard) -> InteractionNote? {
    switch effect.kind {
    case .edict where target.refusesOpponentSacrifice:
        return InteractionNote(
            kind: .outcome, title: "\(target.name): soupeř tě nedonutí obětovat",
            text: "\(target.labelCapitalized) říká, že kouzla a schopnosti soupeřů tě nemůžou donutit obětovat permanenty. "
                + "Obětování od \(source.name) proto vůbec neproběhne, nic neobětuješ (ani jiného tvora). "
                + "Zákaz („can't“) má přednost před tím, co efekt dovoluje nebo nařizuje. Ostatní části \(source.name) fungují dál.",
            rule: "101", topics: ["sacrifice", "can't cause you to sacrifice"]
        )
    case .damage where target.preventsDamageToSelf && !source.says("damage can't be prevented"),
         .fight where target.preventsDamageToSelf && !source.says("damage can't be prevented"):
        return InteractionNote(
            kind: .outcome, title: "Poškození \(target.name) se zabrání",
            text: "\(target.labelCapitalized) má zabránění veškerého poškození, které by jí bylo způsobeno, takže jí \(source.name) neublíží.",
            rule: "614", topics: ["prevent", "damage"]
        )
    default:
        return nil
    }
}

/// Cílení: shroud, hexproof, ochrana (protection) a ward. `nil`, když cílit jde bez potíží.
private func targetingNote(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> InteractionNote? {
    let title = "\(source.name) nemůže zacílit \(target.name)"
    let topics = ["target", "can't be the target"]
    if target.has("shroud") {
        return InteractionNote(kind: .outcome, title: title,
                               text: "\(target.labelCapitalized) má shroud: nikdo na ni nemůže cílit, takže \(source.name) ji nezasáhne\(condition).",
                               rule: "702.18", topics: topics + ["shroud"])
    }
    if target.has("hexproof") {
        if let quality = target.hexproofFrom {
            let protected = colorCode[quality].map { source.colors.contains($0) } ?? source.types.contains(quality)
            if protected {
                return InteractionNote(kind: .outcome, title: title,
                                       text: "\(target.labelCapitalized) má hexproof from \(quality): soupeři na ni nemůžou cílit "
                                           + "takovými kouzly a schopnostmi, takže \(source.name) ji nezasáhne.",
                                       rule: "702.11", topics: topics + ["hexproof"])
            }
        } else {
            return InteractionNote(kind: .outcome, title: title,
                                   text: "\(target.labelCapitalized) má hexproof: soupeř na ni nemůže cílit kouzly ani schopnostmi. "
                                       + "Na plošné efekty, které necílí, hexproof nefunguje.",
                                   rule: "702.11", topics: topics + ["hexproof"])
        }
    }
    if target.isProtected(from: source) {
        return InteractionNote(kind: .outcome, title: title,
                               text: "\(target.labelCapitalized) má ochranu (protection from \(target.protections.joined(separator: ", "))), "
                                   + "která se týká i karty \(source.name): nejde na ni cílit a poškození od ní je zabráněno.",
                               rule: "702.16", topics: topics + ["protection"])
    }
    if let cost = target.wardCost {
        let price = cost.isEmpty ? "cenu za ward" : cost
        return InteractionNote(kind: .outcome, title: "Ward: \(target.name) se brání",
                               text: "Když \(source.name) zacílí \(target.name), spustí se ward. Pokud hráč, který cílil, nezaplatí \(price), "
                                   + "kouzlo nebo schopnost se zruší (counter) a nic neudělá. Ward je spouštěná schopnost, takže se dá zaplatit až po zacílení.",
                               rule: "702.21", topics: ["ward"])
    }
    return nil
}

private func kindNotes(_ effect: CardEffect, _ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    switch effect.kind {
    case .destroy: return destroyNotes(source, target, condition: condition)
    case .exile: return exileNotes(source, target, condition: condition)
    case .damage(let amount): return damageNotes(amount, source, target, condition: condition)
    case .shrink(let amount): return shrinkNotes(amount, permanent: false, source, target, condition: condition)
    case .minusCounters(let amount): return shrinkNotes(amount, permanent: true, source, target, condition: condition)
    case .bounce: return [bounceNote(source, target, condition: condition)]
    case .edict: return edictNotes(source, target, condition: condition)
    case .counterSpell: return counterNotes(source, target, sentence: effect.sentence, condition: condition)
    case .counterAbility: return [counterAbilityNote(source, target)]
    case .steal:
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) ukradne \(target.name)",
            text: "Ovládání \(target.name) přejde na druhého hráče\(condition). Nový majitel s ní v tom tahu nemůže útočit ani používat schopnosti s {T}, "
                + "pokud nemá haste (vyvolávací únava). Aury a žetony na ní zůstanou.",
            rule: "302.6", topics: ["control", "gain control"]
        )]
    case .fight: return fightNotes(source, target, condition: condition)
    case .loseAbilities:
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) ztratí schopnosti",
            text: "\(source.name) vezme \(target.name) všechny schopnosti\(condition), včetně klíčových slov jako indestructible nebo hexproof. "
                + "Co dostane později jiným efektem, zase má (vrstva 6, rozhoduje časové razítko).",
            rule: "613", topics: ["loses all abilities", "layer", "timestamp"]
        )]
    }
}

private func leaveNotes(_ target: InteractionCard, dies: Bool) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    if dies, target.diesTrigger {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name): „když zemře“ se spustí",
            text: "\(target.name) jde do hřbitova, takže se spustí její schopnost „when ~ dies“. Spouští se, i když ji zničil soupeř.",
            rule: "603", topics: ["dies", "leaves the battlefield"]
        ))
    }
    if dies, target.has("undying") {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) se vrátí (undying)",
            text: "Pokud na ní nebyl žeton +1/+1, vrátí se z hřbitova na bojiště s žetonem +1/+1.",
            rule: "702.93", topics: ["undying"]
        ))
    }
    if dies, target.has("persist") {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) se vrátí (persist)",
            text: "Pokud na ní nebyl žeton -1/-1, vrátí se z hřbitova na bojiště s žetonem -1/-1.",
            rule: "702.79", topics: ["persist"]
        ))
    }
    return notes
}

private func destroyNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    if target.has("indestructible") {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) nezničí \(target.name)",
            text: "\(target.labelCapitalized) je indestructible: efekty „destroy“ ji nezničí\(condition), zůstane na bojišti. "
                + "Projde jen vyhoštění, obětování, vrácení do ruky nebo snížení odolnosti na 0.",
            rule: "702.12", topics: ["indestructible", "destroy"]
        )]
    }
    if target.regenerates, !source.says("can't be regenerated") {
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) se může regenerovat",
            text: "\(source.name) by \(target.name) zničila\(condition), ale ta se může v reakci regenerovat: místo zničení se tapne, "
                + "odstraní se z boje a zmizí z ní poškození. Regenerovat je potřeba dřív, než se zničení vyhodnotí.",
            rule: "701.19", topics: ["regenerate", "destroy"]
        )]
    }
    var notes = [InteractionNote(
        kind: .outcome, title: "\(source.name) zničí \(target.name)",
        text: "\(target.labelCapitalized) se zničí a jde do hřbitova\(condition)."
            + (source.says("can't be regenerated") && target.regenerates ? " Regenerovat se nesmí." : ""),
        rule: "701.8", topics: ["destroy"]
    )]
    notes += leaveNotes(target, dies: target.isCreature)
    return notes
}

private func exileNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    let returns = source.says("return (it|that card|the exiled card|those cards)[^.]*to the battlefield")
    var text = "\(target.labelCapitalized) jde do exilu\(condition). Neumře, takže se nespustí „when ~ dies“, undying ani persist, "
        + "a nezachrání ji indestructible ani regenerace."
    if returns {
        text += " Pak se vrátí na bojiště jako nový objekt: bez žetonů, aur a poškození, a znovu se spustí „when ~ enters“."
    }
    var notes = [InteractionNote(
        kind: .outcome, title: returns ? "\(source.name) \(target.name) vyhostí a vrátí" : "\(source.name) vyhostí \(target.name)",
        text: text, rule: "701.13", topics: ["exile", "indestructible"]
    )]
    if returns, target.entersTrigger {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) znovu přijde na bojiště",
            text: "Po návratu z exilu se znovu spustí její „when ~ enters“.",
            rule: "400.7", topics: ["enters", "new object"]
        ))
    }
    return notes
}

private func damageNotes(_ amount: Int?, _ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    if target.isProtected(from: source) {
        return [InteractionNote(
            kind: .outcome, title: "Poškození od \(source.name) se zabrání",
            text: "\(target.labelCapitalized) má ochranu, která se týká karty \(source.name): veškeré poškození od ní je zabráněno, "
                + "i když necílí (např. „each creature“).",
            rule: "702.16", topics: ["protection", "damage", "prevent"]
        )]
    }
    if target.types.contains("planeswalker"), !target.isCreature {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) zraní planeswalkera",
            text: "Poškození planeswalkerovi \(target.name) sebere stejný počet žetonů věrnosti\(condition). Při 0 věrnosti jde do hřbitova.",
            rule: "306", topics: ["loyalty", "damage"]
        )]
    }
    guard target.isCreature else { return [] }
    let deathtouch = source.has("deathtouch")
    let infect = source.has("infect") || source.has("wither")
    guard let toughness = target.toughness else {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) zraní \(target.name)",
            text: "Odolnost \(target.name) se počítá ze hry (*), takže záleží na stavu stolu. Tvor zemře, když poškození dosáhne jeho odolnosti\(condition).",
            rule: "704", topics: ["damage", "lethal damage"]
        )]
    }
    let amountText = amount.map(String.init) ?? "X"
    if infect {
        let dead = amount.map { $0 >= toughness } ?? false
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) dá \(target.name) žetony -1/-1",
            text: "\(source.name) má infect/wither: poškození tvorům dává žetony -1/-1 (\(amountText)). Ty zůstanou natrvalo a "
                + (dead ? "odolnost klesne na 0, takže \(target.name) zemře i jako indestructible." : "zmenší ji."),
            rule: source.has("infect") ? "702.90" : "702.80", topics: ["-1/-1 counter", "infect", "wither"]
        )]
    }
    let lethal = deathtouch || (amount.map { $0 >= toughness } ?? false)
    if target.has("indestructible") {
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) poškození přežije",
            text: "\(source.name) jí způsobí \(amountText) poškození\(condition), ale \(target.name) je indestructible: "
                + "ani smrtelné poškození (ani deathtouch) ji nezničí. Poškození zmizí na konci tahu.",
            rule: "702.12", topics: ["indestructible", "damage", "deathtouch"]
        )]
    }
    if amount == nil, !deathtouch {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) zabije \(target.name), když X ≥ \(toughness)",
            text: "\(target.labelCapitalized) má odolnost \(toughness). Zemře, když jí X poškození dosáhne\(condition).",
            rule: "704", topics: ["damage", "lethal damage"]
        )]
    }
    if lethal {
        var notes = [InteractionNote(
            kind: .outcome, title: "\(source.name) zabije \(target.name)",
            text: deathtouch
                ? "\(source.name) má deathtouch: stačí jakékoli poškození a \(target.name) zemře\(condition)."
                : "\(amountText) poškození stačí na odolnost \(toughness), \(target.name) zemře\(condition).",
            rule: deathtouch ? "702.2" : "704", topics: ["damage", "lethal damage", "deathtouch"]
        )]
        if target.regenerates {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(target.name) se může regenerovat",
                text: "Smrtelné poškození tvora ničí, takže ho regenerace (zaplacená předem) zachrání.",
                rule: "701.19", topics: ["regenerate"]
            ))
        }
        notes += leaveNotes(target, dies: true)
        return notes
    }
    return [InteractionNote(
        kind: .outcome, title: "\(target.name) přežije",
        text: "\(amountText) poškození nestačí na odolnost \(toughness), \(target.name) přežije\(condition). Poškození zmizí na konci tahu.",
        rule: "704", topics: ["damage"]
    )]
}

private func shrinkNotes(_ amount: Int?, permanent: Bool, _ source: InteractionCard, _ target: InteractionCard,
                         condition: String) -> [InteractionNote] {
    guard target.isCreature else { return [] }
    let rule = "704"
    let topics = permanent ? ["-1/-1 counter", "toughness 0"] : ["toughness 0", "-x/-x"]
    let how = permanent ? "Žetony -1/-1 zůstávají natrvalo" : "Zmenšení platí do konce tahu"
    var notes: [InteractionNote] = []
    if let amount, let toughness = target.toughness {
        if amount >= toughness {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(target.name) zemře na odolnost 0",
                text: "\(source.name) jí sníží odolnost na \(toughness - amount)\(condition). Tvor s odolností 0 nebo méně jde do hřbitova "
                    + "jako stavová akce, takže nepomůže indestructible ani regenerace.",
                rule: rule, topics: topics + ["indestructible"]
            ))
            notes += leaveNotes(target, dies: true)
        } else {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(target.name) se zmenší, ale přežije",
                text: "Odolnost klesne na \(toughness - amount)\(condition). \(how).",
                rule: rule, topics: topics
            ))
        }
    } else {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) se zmenší",
            text: "Když odolnost klesne na 0 nebo méně, \(target.name) zemře i jako indestructible\(condition). \(how).",
            rule: rule, topics: topics + ["indestructible"]
        ))
    }
    if permanent, target.says("\\+1/\\+1 counter") {
        notes.append(InteractionNote(
            kind: .outcome, title: "Žetony +1/+1 a -1/-1 se ruší",
            text: "Když má permanent žetony +1/+1 i -1/-1 zároveň, po páru se odstraní (stavová akce).",
            rule: "704", topics: ["+1/+1 counter", "-1/-1 counter"]
        ))
    }
    return notes
}

private func bounceNote(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> InteractionNote {
    InteractionNote(
        kind: .outcome, title: "\(source.name) vrátí \(target.name) do ruky",
        text: "\(target.labelCapitalized) se vrátí majiteli do ruky\(condition). Neumře (indestructible nepomůže, „dies“ se nespustí), "
            + "ztratí žetony a aury a při dalším zahrání je to nový objekt. Žeton by přestal existovat.",
        rule: "400.7", topics: ["owner's hand", "return"]
    )
}

private func edictNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    var notes = [InteractionNote(
        kind: .outcome, title: "\(source.name): obětování",
        text: "\(source.name) nutí hráče obětovat permanent; vybírá si sám hráč, který obětuje. Pokud je \(target.name) jediná, která sedí, "
            + "musí ji obětovat\(condition). Necílí ji to, takže nepomůže hexproof, shroud, ward, ochrana ani indestructible.",
        rule: "701.21", topics: ["sacrifice", "indestructible", "hexproof"]
    )]
    notes += leaveNotes(target, dies: target.isCreature)
    return notes
}

private func counterNotes(_ source: InteractionCard, _ target: InteractionCard, sentence: String, condition: String) -> [InteractionNote] {
    if target.has("split second") {
        return [InteractionNote(
            kind: .outcome, title: "Na \(target.name) se nedá odpovědět",
            text: "\(target.labelCapitalized) má split second: dokud je na zásobníku, nikdo nemůže sesílat kouzla ani aktivovat schopnosti "
                + "(kromě manových). \(source.name) ji proto nezruší.",
            rule: "702.61", topics: ["split second", "counter"]
        )]
    }
    if target.cantBeCountered {
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) nejde zrušit",
            text: "\(target.labelCapitalized) „can't be countered“. \(source.name) ji může zacílit, ale nezruší ji; "
                + "ostatní části efektu (třeba lízání) proběhnou.",
            rule: "701.6", topics: ["can't be countered", "counter"]
        )]
    }
    var text = "Když \(target.name) sešle druhý hráč, \(source.name) ji může zrušit\(condition), dokud je na zásobníku: "
        + "nevyhodnotí se a jde do hřbitova."
    if sentence.contains("unless its controller pays") || sentence.contains("unless that player pays") {
        text += " Zruší ji jen tehdy, když hráč nezaplatí požadovanou cenu."
    }
    if target.isPermanent {
        text += " Na bojiště tedy vůbec nepřijde, takže se nespustí ani „when ~ enters“."
    }
    var notes = [InteractionNote(kind: .outcome, title: "\(source.name) zruší \(target.name)", text: text,
                                 rule: "701.6", topics: ["counter", "spell"])]
    if target.castTrigger {
        notes.append(InteractionNote(
            kind: .outcome, title: "„When you cast“ proběhne i tak",
            text: "Schopnost \(target.name) „when you cast“ se spustí už při seslání a jde na zásobník nad kouzlo. "
                + "Vyhodnotí se, i když se samotné kouzlo zruší.",
            rule: "603", topics: ["when you cast", "counter"]
        ))
    }
    return notes
}

private func counterAbilityNote(_ source: InteractionCard, _ target: InteractionCard) -> InteractionNote {
    InteractionNote(
        kind: .outcome, title: "\(source.name) zruší schopnost \(target.name)",
        text: "\(source.name) ruší spouštěné nebo aktivované schopnosti na zásobníku (ne samotnou kartu). Zruší třeba schopnost "
            + "\(target.name), která se právě spustila nebo aktivovala; zaplacená cena se nevrací.",
        rule: "701.6", topics: ["counter", "ability"]
    )
}

private func fightNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    guard target.isCreature else { return [] }
    if target.isProtected(from: source) {
        return [InteractionNote(
            kind: .outcome, title: "Souboj od \(source.name) nic neudělá",
            text: "\(target.labelCapitalized) má ochranu, která se týká \(source.name): nejde zacílit a poškození se zabrání.",
            rule: "702.16", topics: ["protection", "fight"]
        )]
    }
    return [InteractionNote(
        kind: .outcome, title: "\(source.name): tvor udeří \(target.name)",
        text: "Tvor, kterého \(source.name) vybere, způsobí \(target.name) poškození rovné své síle\(condition) (u „fight“ vrací úder i \(target.name)). "
            + "Deathtouch a lifelink toho tvora platí i tady. \(target.name) zemře, když poškození dosáhne odolnosti"
            + (target.toughness.map { " \($0)" } ?? "")
            + (target.has("indestructible") ? ", ale je indestructible, takže přežije." : "."),
        rule: "701.14", topics: ["fight", "damage"]
    )]
}

// MARK: - Obě karty naráz

func pairNotes(_ first: InteractionCard, _ second: InteractionCard) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    for (one, other) in [(first, second), (second, first)] {
        if one.has("lifelink"), other.says("(players|your opponents|each opponent) can't gain life") {
            notes.append(InteractionNote(
                kind: .outcome, title: "Lifelink nic nepřidá",
                text: "\(one.name) má lifelink, ale \(other.name) zakazuje získávat životy. Poškození se způsobí normálně, životy nepřibudou.",
                rule: "702.15", topics: ["lifelink", "gain life"]
            ))
        }
        if one.diesTrigger || one.usesGraveyard,
           other.says("would (be put into|die)[^.]*graveyard[^.]*exile it instead|would die, exile it instead") {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(one.name) do hřbitova nedojde",
                text: "\(other.name) posílá karty, které by šly do hřbitova, do exilu. \(one.name) proto „neumře“: "
                    + "nespustí se „when ~ dies“ a nedá se použít ani ze hřbitova.",
                rule: "614", topics: ["exile it instead", "dies", "graveyard"]
            ))
        }
        if one.usesGraveyard, other.says("exile [^.]*graveyard") {
            notes.append(InteractionNote(
                kind: .timing, title: "Hřbitov: kdo dřív",
                text: "\(other.name) umí vyhostit kartu nebo celý hřbitov. Když ji použije v reakci, dřív než \(one.name) ze hřbitova "
                    + "vytáhneš, nebude co použít. Když už je schopnost \(one.name) na zásobníku, vyhoštění ji nezruší, jen může zmizet cíl.",
                rule: "117", topics: ["graveyard", "exile"]
            ))
        }
        if one.entersTrigger, other.says("(creatures|permanents)[^.]*entering[^.]*don't cause abilities to trigger") {
            notes.append(InteractionNote(
                kind: .outcome, title: "„When ~ enters“ se nespustí",
                text: "\(other.name) zakazuje spouštět schopnosti příchodem na bojiště, takže schopnost \(one.name) při příchodu neproběhne.",
                rule: "603", topics: ["enters", "trigger"]
            ))
        }
        if one.has("protection") || one.says("prevent"), other.says("damage can't be prevented") {
            notes.append(InteractionNote(
                kind: .outcome, title: "Poškození nejde zabránit",
                text: "\(other.name) říká, že poškození nejde zabránit. Ochrana (protection) ani jiné zabránění u \(one.name) tedy poškození nezastaví.",
                rule: "614", topics: ["prevent", "can't be prevented"]
            ))
        }
        if other.says("(enters|enter) (the battlefield )?as a copy of|create a token that's a copy of|becomes a copy of"), one.isPermanent {
            notes.append(InteractionNote(
                kind: .rule, title: "\(other.name) může kopírovat \(one.name)",
                text: "Kopie převezme jen to, co je vytištěné (jméno, cenu, typy, text, sílu/odolnost), ne žetony, aury, "
                    + "vybavení ani efekty, které na \(one.name) zrovna působí.",
                rule: "707", topics: ["copy"]
            ))
        }
    }
    for (one, other) in [(first, second), (second, first)] {
        if one.cantLose || one.opponentsCantWin, other.winsOrMakesLose {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(one.name): tahle výhra neprojde",
                text: one.cantLose
                    ? "Dokud je \(one.name) na bojišti, její hráč nemůže prohrát a soupeři nemůžou vyhrát, takže efekt „win/lose the game“ "
                        + "od \(other.name) nic neudělá. Nejdřív je potřeba \(one.name) odstranit."
                    : "\(one.name) zakazuje soupeřům vyhrát hru, takže „you win the game“ od \(other.name) nic neudělá.",
                rule: "104", topics: ["lose the game", "win the game"]
            ))
        }
        if one.silencesOpponentsOnOwnTurn, other.isInstantSpeed {
            notes.append(InteractionNote(
                kind: .timing, title: "V tahu \(one.name) se neodpovídá",
                text: "Během tahu hráče, který ovládá \(one.name), nemůže druhý hráč sesílat kouzla, takže \(other.name) "
                    + "zahraje jen ve svém tahu (a v tahu ostatních hráčů).",
                rule: "101", topics: ["can't cast spells during your turn"]
            ))
        }
        if one.stopsSearch, other.searchesLibrary {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(other.name) nemůže prohledat knihovnu",
                text: "\(one.name) zakazuje prohledávat knihovny. Část efektu \(other.name), která hledá v knihovně, neproběhne; zbytek ano.",
                rule: "101", topics: ["search", "library"]
            ))
        }
    }
    if first.hasReplacement, second.hasReplacement {
        notes.append(InteractionNote(
            kind: .rule, title: "Dva náhradní efekty",
            text: "Obě karty mají náhradní efekt („instead“, „enters with“ …). Když se oba týkají stejné události, "
                + "pořadí volí hráč, kterého se událost týká (nebo ovladatel ovlivněného objektu); každý se použije jen jednou.",
            rule: "614", topics: ["replacement effect", "instead"]
        ))
    }
    if first.changesOthers, second.changesOthers {
        notes.append(InteractionNote(
            kind: .rule, title: "Stálé efekty se skládají po vrstvách",
            text: "Obě karty trvale mění jiné objekty. Efekty se použijí po vrstvách (kopie, ovládání, text, typ, barva, schopnosti, síla/odolnost) "
                + "a uvnitř vrstvy podle časového razítka: co přišlo na bojiště později, použije se později.",
            rule: "613", topics: ["layer", "timestamp", "dependency"]
        ))
    }
    if first.hasTriggers, second.hasTriggers {
        notes.append(InteractionNote(
            kind: .rule, title: "Obě schopnosti se spustí naráz",
            text: "Když se schopnosti obou karet spustí současně, napřed dá své na zásobník hráč na tahu, pak ten druhý (APNAP). "
                + "Vyhodnotí se proto nejdřív schopnost hráče, který na tahu není. Své vlastní schopnosti si každý seřadí, jak chce.",
            rule: "603", topics: ["trigger", "apnap", "same time"]
        ))
    }
    return notes
}

// MARK: - Souboj

func combatNotes(_ mine: InteractionCard, _ theirs: InteractionCard) -> [InteractionNote] {
    guard mine.isCreature, theirs.isCreature else { return [] }
    guard mine.power != nil, mine.toughness != nil, theirs.power != nil, theirs.toughness != nil else {
        return [InteractionNote(
            kind: .combat, title: "Souboj záleží na stavu hry",
            text: "Síla nebo odolnost jedné z karet se počítá ze hry (*). Souboj proto nespočítám; rozhoduje, kolik má ve hře.",
            rule: "510", topics: ["combat damage"]
        )]
    }
    var notes: [InteractionNote] = []
    for (attacker, blocker) in [(mine, theirs), (theirs, mine)] {
        if let groups = firstGroups("(plains|island|swamp|mountain|forest)walk", in: attacker.text) {
            let land = groups[1].capitalized
            notes.append(InteractionNote(
                kind: .combat, title: "\(attacker.name) má \(groups[0])",
                text: "Když hráč, na kterého \(attacker.name) útočí, ovládá zemi typu \(land), nejde ji vůbec zablokovat, takže ani \(blocker.name) ji nezastaví. "
                    + "Bez takové země platí souboj níž.",
                rule: "702.14", topics: ["landwalk", groups[0]]
            ))
        }
        if let note = combatNote(attacker: attacker, blocker: blocker) { notes.append(note) }
    }
    return notes
}

/// Proč `blocker` nemůže blokovat `attacker`, nebo `nil`, když může.
func blockRestriction(attacker: InteractionCard, blocker: InteractionCard) -> (reason: String, rule: String)? {
    if blocker.says("~ can't block") { return ("\(blocker.name) nemůže blokovat", "509") }
    if attacker.says("~ can't be blocked(\\.|$|\\n)") { return ("\(attacker.name) nejde zablokovat", "509") }
    if attacker.has("flying"), !blocker.has("flying"), !blocker.has("reach") {
        return ("\(attacker.name) létá (flying) a \(blocker.name) nemá flying ani reach", "702.9")
    }
    if attacker.has("shadow") != blocker.has("shadow") { return ("shadow blokuje jen shadow", "702.28") }
    if attacker.has("fear"), !blocker.types.contains("artifact"), !blocker.colors.contains("B") {
        return ("\(attacker.name) má fear: blokovat ji může jen artefakt nebo černý tvor", "702.36")
    }
    if attacker.has("intimidate"), !blocker.types.contains("artifact"), blocker.colors.isDisjoint(with: attacker.colors) {
        return ("\(attacker.name) má intimidate: blokovat ji může jen artefakt nebo tvor se společnou barvou", "702.13")
    }
    if attacker.isProtected(from: blocker) { return ("\(attacker.name) má ochranu před \(blocker.name)", "702.16") }
    if attacker.has("menace") { return ("\(attacker.name) má menace: sama ji \(blocker.name) zablokovat nemůže, potřeba jsou dva blokující", "702.111") }
    return nil
}

private struct Combatant {
    let card: InteractionCard
    var damage = 0
    var minusCounters = 0
    var deathtouchHit = false

    init(_ card: InteractionCard) { self.card = card }

    var toughness: Int { (card.toughness ?? 0) - minusCounters }
    var power: Int { max(0, (card.power ?? 0) - minusCounters) }
    var isDead: Bool {
        if toughness <= 0 { return true }
        if card.has("indestructible") { return false }
        return damage >= toughness || deathtouchHit
    }
    /// Kolik poškození ještě stačí na smrt (u deathtouch útočníka 1).
    func lethal(from source: InteractionCard) -> Int {
        source.has("deathtouch") ? 1 : max(0, toughness - damage)
    }
}

private func combatNote(attacker attackerCard: InteractionCard, blocker blockerCard: InteractionCard) -> InteractionNote? {
    let heading = "Útočí \(attackerCard.label), blokuje \(blockerCard.label)"
    if attackerCard.has("defender") { return nil }
    if let restriction = blockRestriction(attacker: attackerCard, blocker: blockerCard) {
        return InteractionNote(
            kind: .combat, title: "\(attackerCard.name) útočí, \(blockerCard.name) neblokuje",
            text: "\(heading.prefix(1).uppercased() + heading.dropFirst()): nejde to, protože \(restriction.reason).",
            rule: restriction.rule, topics: ["block"]
        )
    }
    var attacker = Combatant(attackerCard)
    var blocker = Combatant(blockerCard)
    var trampled = 0
    var lifeGained: [String: Int] = [:]
    var facts: [String] = []

    func hit(_ source: inout Combatant, _ target: inout Combatant, isAttacker: Bool) {
        let amount = source.power
        guard amount > 0 else { return }
        if target.card.isProtected(from: source.card) {
            facts.append("poškození od \(source.card.name) zabrání ochrana")
            return
        }
        var toTarget = amount
        if isAttacker, source.card.has("trample") {
            toTarget = min(amount, target.lethal(from: source.card))
            trampled += amount - toTarget
        }
        if source.card.has("infect") || source.card.has("wither") {
            target.minusCounters += toTarget
        } else {
            target.damage += toTarget
        }
        if source.card.has("deathtouch"), toTarget > 0 { target.deathtouchHit = true }
        if source.card.has("lifelink") { lifeGained[source.card.name, default: 0] += amount }
    }

    let strikesFirst = { (card: InteractionCard) in card.has("first strike") || card.has("double strike") }
    let strikesRegular = { (card: InteractionCard) in !card.has("first strike") || card.has("double strike") }
    let firstStep = strikesFirst(attackerCard) || strikesFirst(blockerCard)
    if firstStep {
        let attackerHits = strikesFirst(attackerCard), blockerHits = strikesFirst(blockerCard)
        var attackerCopy = attacker, blockerCopy = blocker
        if attackerHits { hit(&attackerCopy, &blocker, isAttacker: true) }
        if blockerHits { hit(&blockerCopy, &attacker, isAttacker: false) }
        let striker = [attackerHits ? attackerCard.name : nil, blockerHits ? blockerCard.name : nil].compactMap { $0 }
        facts.append("\(striker.joined(separator: " a ")) udeří jako první (first strike)")
    }
    if !attacker.isDead, !blocker.isDead {
        let attackerHits = strikesRegular(attackerCard), blockerHits = strikesRegular(blockerCard)
        var attackerCopy = attacker, blockerCopy = blocker
        if attackerHits { hit(&attackerCopy, &blocker, isAttacker: true) }
        if blockerHits { hit(&blockerCopy, &attacker, isAttacker: false) }
    } else if !attacker.isDead, blocker.isDead, attackerCard.has("double strike"), attackerCard.has("trample") {
        trampled += attacker.power
    } else if attacker.isDead, firstStep, strikesFirst(blockerCard), !strikesFirst(attackerCard) {
        facts.append("\(attackerCard.name) zemře dřív, než stihne udeřit")
    } else if blocker.isDead, firstStep, strikesFirst(attackerCard), !strikesFirst(blockerCard) {
        facts.append("\(blockerCard.name) zemře dřív, než stihne udeřit")
    }
    if attackerCard.has("deathtouch") || blockerCard.has("deathtouch") { facts.append("deathtouch zabije i jedním bodem poškození") }
    if attacker.card.has("indestructible") || blocker.card.has("indestructible") {
        facts.append("indestructible tvor smrtelné poškození přežije")
    }
    if trampled > 0 { facts.append("\(trampled) poškození projde přes blokujícího na hráče (trample)") }
    for (name, life) in lifeGained.sorted(by: { $0.key < $1.key }) { facts.append("\(name) dá svému hráči \(life) životů (lifelink)") }

    let outcome: String = switch (attacker.isDead, blocker.isDead) {
    case (true, true): "zemřou obě"
    case (true, false): "\(attackerCard.name) zemře, \(blockerCard.name) přežije"
    case (false, true): "\(blockerCard.name) zemře, \(attackerCard.name) přežije"
    case (false, false): "obě přežijí"
    }
    let title = "\(attackerCard.describesPT()) útočí, \(blockerCard.describesPT()) blokuje"
    var text = heading + ": " + outcome + "."
    if !facts.isEmpty { text += " " + facts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: ". ") + "." }
    return InteractionNote(kind: .combat, title: title, text: text, rule: "510",
                           topics: ["combat damage", "block", "first strike", "deathtouch", "trample"])
}

// MARK: - Načasování a zásobník

func timingNotes(_ mine: InteractionCard, _ theirs: InteractionCard) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    for card in [mine, theirs] {
        notes.append(InteractionNote(kind: .timing, title: "Kdy jde zahrát \(card.name)", text: speedText(card),
                                     rule: card.isLand ? "305" : (card.isInstantSpeed ? "117" : "307"),
                                     topics: []))
        if card.has("split second") {
            notes.append(InteractionNote(
                kind: .timing, title: "\(card.name) má split second",
                text: "Dokud je \(card.name) na zásobníku, nikdo na ni neodpoví kouzlem ani aktivovanou schopností (jen manovými). "
                    + "Spouštěné schopnosti se spouštět dál můžou.",
                rule: "702.61", topics: ["split second"]
            ))
        }
    }
    let canRespond = [mine, theirs].filter { $0.isInstantSpeed || !$0.activatedAbilities.isEmpty }
    if !canRespond.isEmpty {
        let names = canRespond.map(\.name).joined(separator: " i ")
        notes.append(InteractionNote(
            kind: .timing, title: "Kdo odpoví později, vyhodnotí se dřív",
            text: "\(names) \(canRespond.count > 1 ? "jdou" : "jde") použít i v reakci, když je něco na zásobníku. "
                + "Zásobník se vyhodnocuje odshora: co se zahraje nebo aktivuje později, proběhne dřív. "
                + "Typicky: soupeř zahraje odstranění, ty v reakci aktivuješ schopnost (třeba obětování nebo ochranu) a ta proběhne první.",
            rule: "117", topics: ["stack", "respond", "in response"]
        ))
    }
    return notes
}

private func speedText(_ card: InteractionCard) -> String {
    if card.isLand {
        return "\(card.name) je země: zahraješ ji jednou za tah ve své hlavní fázi s prázdným zásobníkem. Nejde na zásobník, nedá se na ni odpovědět."
    }
    var text: String
    if card.types.contains("instant") {
        text = "\(card.name) je instant: jde zahrát kdykoli máš prioritu, i v tahu soupeře a v reakci na jeho kouzlo."
    } else if card.has("flash") {
        text = "\(card.name) má flash: jde zahrát kdykoli, jako instant, i v tahu soupeře."
    } else {
        text = "\(card.name) jde zahrát jen ve vlastním tahu v hlavní fázi s prázdným zásobníkem, takže jí na nic neodpovíš."
    }
    let abilities = card.activatedAbilities
    if !abilities.isEmpty {
        let sorcery = abilities.allSatisfy { $0.contains("activate only as a sorcery") || $0.hasPrefix("+") || $0.hasPrefix("−") || $0.hasPrefix("-") }
        text += sorcery
            ? " Její aktivované schopnosti jen ve tvém tahu, jako sorcery."
            : " Na bojišti má aktivovanou schopnost, kterou jde použít i v reakci (jako instant)."
    }
    return text
}

// MARK: - Regulární výrazy

/// Skupiny prvního výskytu (0 = celý výskyt), nebo `nil`.
func firstGroups(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range) else { return nil }
    return (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
    }
}

private func replacing(_ pattern: String, in text: String, with template: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
    return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
}

private func containsWord(_ word: String, in text: String) -> Bool {
    firstGroups("(^|[^a-z])\(NSRegularExpression.escapedPattern(for: word))([^a-z]|$)", in: text) != nil
}
