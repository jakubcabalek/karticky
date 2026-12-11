import Foundation

// Věty z fronty „K dořešení“ (karty 101–250), které obecná gramatika nečetla a které jdou zahrát přesně.
// Odděleně od `EngineParse.swift`, aby se dávky karet z různých vláken netloukly v jednom souboru.

private enum QueuePatterns {
    static let thirdOfLife = Rx(#"each player loses a third of their life, rounded up"#)
    static let tribePump = Rx(#"(?:^|: |, |\. )([a-z]+s) you control get \+(\d+)/\+(\d+) until end of turn"#)
    static let whereX = Rx(#"where x is the number of ([^.,]+)"#)
    static let populate = Rx(#"\bpopulate\b|create a token that's a copy of target token you control"#)
    static let adapt = Rx(#"\badapt (\d+)"#)
    static let graveToTop = Rx(#"put target ([a-z ]*?)card from your graveyard on top of your library"#)
    static let monstrosity = Rx(#"\bmonstrosity (\d+)"#)
    static let powerLoss = Rx(#"(target opponent|each opponent) loses life equal to ~'s power"#)
    static let goreclaw = Rx(#"^creature spells you cast with power (\d+) or greater cost \{(\d+)\} less to cast\.?$"#)
    static let tribeTokens = Rx(#"^(other )?([a-z]+) tokens you control have ([a-z, ]+)\.?$"#)
    static let twoTribeMana = Rx(#"^each ([a-z]+) and ([a-z]+) you control has "\{t\}: add (\{[wubrgc]\})\."\.?$"#)
    static let sparkDouble = Rx(#"^have ~ enter as a copy of a creature or planeswalker you control, except it enters with an additional \+1/\+1 counter on it"#)
    static let allTribeMana = Rx(#"^all ([a-z]+)s have "\{t\}: add (\{[wubrgc]\}|one mana of any color)\."\.?$"#)
    static let castKind = Rx(#"^whenever you cast an? ([a-z]+) spell, (.+)$"#)
}

/// Efekty navíc k `readEffects` (už obsahuje, co přečetla obecná gramatika).
func queueEffects(_ text: String, _ effects: inout [Effect]) {
    if QueuePatterns.thirdOfLife.matches(text) { effects.append(.loseThirdOfLife) }
    if text.contains("you control get"), let match = QueuePatterns.tribePump.first(text),
       !["creatures", "permanents", "tokens"].contains(match[1]) {
        effects.append(.pumpTribe(singular(match[1]), power: Int(match[2]) ?? 0, toughness: Int(match[3]) ?? 0))
    }
    if text.contains("you gain half x life and draw half x cards") {
        effects.removeAll { $0 == .gainLife(.x) || $0 == .draw(.x) }
        effects += [.gainLife(.halfX), .draw(.halfX)]
    }
    if QueuePatterns.populate.matches(text) { effects.append(.populate) }
    if let match = QueuePatterns.adapt.first(text) { effects.append(.adapt(Int(match[1]) ?? 1)) }
    if let match = QueuePatterns.graveToTop.first(text) { effects.append(.graveToTop(cardTypes(match[1]))) }
    if let match = QueuePatterns.monstrosity.first(text) { effects.append(.monstrosity(Int(match[1]) ?? 1)) }
    if let match = QueuePatterns.powerLoss.first(text) {
        effects.append(match[1] == "target opponent" ? .loseLifeTarget(.sourcePower) : .loseLifeOpponents(.sourcePower))
    }
    // „… don't untap … for as long as you control ~“: zámek místo jednorázového stunu.
    if text.contains("for as long as you control ~"), text.contains("untap") {
        effects = effects.map { effect in
            if case .tapDown(let count, _) = effect { return .tapLock(count) }
            return effect
        }
    }
    // „Where X is the number of auras you control“: X podle stolu místo X z nákladu.
    if let match = QueuePatterns.whereX.first(text), let count = countPhrase(match[1]) {
        effects = effects.map { $0.replacingX(with: .count(count)) }
    }
}

extension Effect {
    /// Stejný efekt s jiným X (u efektů, kde se „where X is …“ vyskytuje).
    func replacingX(with amount: Amount) -> Effect {
        func swap(_ value: Amount) -> Amount { value == .x ? amount : value }
        switch self {
        case .draw(let value): return .draw(swap(value))
        case .gainLife(let value): return .gainLife(swap(value))
        case .loseLifeOpponents(let value): return .loseLifeOpponents(swap(value))
        case .loseLifeTarget(let value): return .loseLifeTarget(swap(value))
        case .damage(let value, let target): return .damage(swap(value), target)
        case .damageOpponents(let value): return .damageOpponents(swap(value))
        case .pump(let power, let toughness, let keywords): return .pump(power: swap(power), toughness: swap(toughness), keywords: keywords)
        case .pumpSelf(let power, let toughness, let keywords): return .pumpSelf(power: swap(power), toughness: swap(toughness), keywords: keywords)
        case .pumpTeam(let power, let toughness, let keywords): return .pumpTeam(power: swap(power), toughness: swap(toughness), keywords: keywords)
        case .counters(let value, let target): return .counters(swap(value), target)
        case .tokens(let value, let power, let toughness, let keywords, let subtype):
            return .tokens(swap(value), power: power, toughness: toughness, keywords: keywords, subtype: subtype)
        default: return self
        }
    }
}

extension EngineCard {
    /// Trvalé věty z fronty (sleva podle síly, žetony daného typu, klon se žetonem, spouštěče seslání podle podtypu).
    mutating func readQueueStatic(_ text: String) -> Bool {
        if let match = QueuePatterns.goreclaw.first(text) {
            costReductions.append(CostReduction(amount: Int(match[2]) ?? 1, types: .creature, minPower: Int(match[1])))
            return true
        }
        if let match = QueuePatterns.tribeTokens.first(text) {
            let keywords = Abilities.parse(match[3])
            guard !keywords.isEmpty else { return false }
            anthems.append(Anthem(keywords: keywords, othersOnly: !match[1].isEmpty, subtype: singular(match[2]), tokensOnly: true))
            return true
        }
        if let match = QueuePatterns.twoTribeMana.first(text) {
            let mask = ManaBit.mask([match[3].dropFirst().dropLast().uppercased()])
            for kind in [match[1], match[2]] {
                var anthem = Anthem(subtype: kind.hasSuffix("us") ? kind : singular(kind))
                anthem.mana = mask
                anthems.append(anthem)
            }
            return true
        }
        if let match = QueuePatterns.allTribeMana.first(text) {
            // „All Slivers have …“: engine počítá jen s vlastními (cizí slivery v jednom stole jsou vzácné).
            var anthem = Anthem(subtype: match[1])
            anthem.mana = match[2] == "one mana of any color" ? ManaBit.anyColor : ManaBit.mask([match[2].dropFirst().dropLast().uppercased()])
            anthems.append(anthem)
            return true
        }
        if QueuePatterns.sparkDouble.matches(text) {
            clone = .ownCreature
            cloneCounters = 1
            return true
        }
        if let match = QueuePatterns.castKind.first(text),
           !["creature", "noncreature", "artifact", "enchantment", "instant", "sorcery", "white", "blue", "black", "red", "green",
             "multicolored", "historic", "legendary", "kicked"].contains(match[1]) {
            let effects = parseEffects(match[2])
            guard !effects.isEmpty else { return false }
            castWatches.append(match[1] == "colorless" ? CastWatch(colorless: true, effects: effects) : CastWatch(subtype: match[1], effects: effects))
            return true
        }
        return false
    }
}
