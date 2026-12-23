import Foundation

// Efekty jedné karty na druhou: co z textu karty umí zasáhnout a jestli to na druhou kartu platí.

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
            if let color = interactionColorCodes[word], !card.colors.contains(color) { fits = false }
            if word.hasPrefix("non") {
                let negated = String(word.dropFirst(3))
                if card.types.contains(negated) { fits = false }
                if let color = interactionColorCodes[negated], card.colors.contains(color) { fits = false }
                if negated == "legendary", card.isLegendary { fits = false }
            }
        }
    }
    return noun ? fits : nil
}
