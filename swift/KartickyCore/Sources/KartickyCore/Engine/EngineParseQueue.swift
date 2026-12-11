import Foundation

// Věty z fronty „K dořešení“ (karty 101–250), které obecná gramatika nečetla a které jdou zahrát přesně.
// Odděleně od `EngineParse.swift`, aby se dávky karet z různých vláken netloukly v jednom souboru.

/// Podtyp ve filtru spouštěče, za který se dosadí typ zvolený permanentem („of the chosen type“).
let chosenTypeMarker = "(chosen type)"

private enum QueuePatterns {
    static let asLongAsSuffix = Rx(#" as long as (.+?)\.?$"#)
    static let asLongAsPrefix = Rx(#"^as long as ([^,]+), "#)
    static let controlSome = Rx(#"^you control (a|an|another) ([^.]+)$"#)
    static let controlAtLeast = Rx(#"^you control (\w+) or more ([a-z ]+)$"#)
    static let castAtLeast = Rx(#"^you've cast (\w+) or more noncreature spells this turn$"#)
    static let selfBonusKeywords = Rx(#"^~ gets \+(\d+)/\+(\d+) and has ([a-z ,]+?)\.?$"#)
    static let sourceState = Rx(#"^~ is (equipped|enchanted|monstrous)$"#)
    static let selfKeywords = Rx(#"^~ has ([a-z ,]+?)\.?$"#)
    static let chosenTypeWatch = Rx(#"^whenever a creature you control of the chosen type (enters or attacks|enters|attacks), (.+)$"#)
    static let fetchBasic = Rx(#"search your library for a basic ([a-z]+) card, put it onto the battlefield( tapped)?"#)
    static let blinkOwn = Rx(#"exile target non-([a-z]+) creature you control, then return that card to the battlefield under your control"#)
    static let exileUntilEndStep = Rx(#"exile another target creature\. return that card to the battlefield under its owner's control at the beginning of the next end step"#)
    static let opponentEndStepMore = Rx(#"^at the beginning of each opponent's end step, if that player controls more (creatures|lands) than you, (.+)$"#)
    static let edictLostLife = Rx(#"each opponent who lost life this turn sacrifices a creature with the greatest power among creatures they control"#)
    static let distinctPowers = Rx(#"choose any number of creatures with different powers\. those creatures gain double strike until end of turn"#)
    static let minusNonColor = Rx(#"put a -1/-1 counter on each non(white|blue|black|red|green) creature"#)
    static let karoo = Rx(#"^when ~ enters, sacrifice it unless you return an untapped ([a-z]+) you control to its owner's hand\.?$"#)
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
    static let untapCountered = Rx(#"untap each creature you control with a counter on it"#)
    static let raiseTribe = Rx(#"return target ([a-z]+) creature card from your graveyard to the battlefield"#)
    static let chargeSelf = Rx(#"put (a|an|one|two|three|\d+) ([a-z]+) counters? on ~"#)
    static let setBase = Rx(#"has base power and toughness (\d+)/(\d+) until end of turn"#)
    static let teamDamage = Rx(#"^whenever an? ([a-z]+) creature you control deals combat damage to a player$"#)
    static let commanderHead = Rx(#"^whenever (?:a commander you control|your commander) enters or attacks$"#)
    static let enterShieldOrMinus = Rx(#"^~ enters with (a|an|one|two|three|four|five|six) (shield|-1/-1) counters? on (?:it|him|her|them)\.?$"#)
    static let enterKindCounters = Rx(#"^~ enters with (a|an|one|two|three) ([a-z]+) counters? on it\.?$"#)
    static let selfReductionControl = Rx(#"^~ costs \{(\d+)\} less to cast if you control (a|an|\w+ or more) ([^.]+?)\.?$"#)
    static let selfReductionWhere = Rx(#"^~ costs \{x\} less to cast, where x is ([^.]+?)\.?$"#)
    static let selfReductionIf = Rx(#"^~ costs \{(\d+)\} less to cast if you have (\w+) or more ([^.]+?)\.?$"#)
    static let selfReductionX = Rx(#"^~ costs \{x\} less to cast, where x is the total mana value of noncreature artifacts you control\.?$"#)
    static let carefulCultivation = Rx(#"^as long as enchanted permanent is a creature, it gets \+(\d+)/\+(\d+) and has ([a-z]+) and "\{t\}: add ((?:\{[wubrgc]\})+)\."\.?$"#)
    static let removeKindCounters = Rx(#"^remove (a|an|one|two|three|\d+) ([a-z]+) counters? from ~( and sacrifice it)?$"#)
    static let untapCost = Rx(#"^untap (a|an|one|two|three|four|five|fifteen|\d+) tapped ([a-z]+?)s? you control$"#)
}

/// Efekty navíc k `readEffects` (už obsahuje, co přečetla obecná gramatika).
func queueEffects(_ text: String, _ effects: inout [Effect]) {
    if let match = QueuePatterns.fetchBasic.first(text), match[1] != "land" {
        effects.removeAll { if case .rampLand = $0 { true } else if case .landToHand = $0 { true } else { false } }
        effects.append(.fetchBasic(match[1], tapped: !match[2].isEmpty))
    }
    if let match = QueuePatterns.blinkOwn.first(text) {
        effects.removeAll { if case .destroy = $0 { true } else { false } }
        effects.append(.blinkOwn(except: match[1]))
    }
    if QueuePatterns.exileUntilEndStep.matches(text) {
        effects.removeAll { if case .destroy = $0 { true } else { false } }
        effects.append(.exileUntilEndStep)
    }
    if QueuePatterns.edictLostLife.matches(text) {
        effects.removeAll { if case .edict = $0 { true } else { false } }
        effects.append(.edictLostLifeGreatestPower)
    }
    if QueuePatterns.distinctPowers.matches(text) {
        effects.removeAll()
        effects.append(.doubleStrikeDistinctPowers)
    }
    if let match = QueuePatterns.minusNonColor.first(text) {
        effects.removeAll { if case .weakenAll = $0 { true } else { false } }
        let letter = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"][match[1]]!
        effects.append(.minusCounterNonColor(ManaBit.mask([letter])))
    }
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
    if QueuePatterns.untapCountered.matches(text) { effects.append(.untapCountered) }
    if let match = QueuePatterns.raiseTribe.first(text), permanentFilter(match[1]).map { !$0.subtypes.isEmpty } == true {
        effects.removeAll { if case .raise = $0 { true } else { false } }
        effects.append(.raiseTribe(match[1]))
    }
    if let match = QueuePatterns.chargeSelf.first(text), !["+1/+1", "-1/-1", "loyalty"].contains(match[2]) {
        effects.append(.chargeSelf(number(match[1])))
    }
    if text.contains("remove all"), text.contains("add one mana of any color for each") { effects.append(.manaFromCounters) }
    if text.contains("you win the game") { effects.append(.winGame) }
    if text.contains("each opponent draws a card"), text.contains("you draw a card for each card drawn this way") {
        effects.removeAll { $0 == .draw(.fixed(1)) }
        effects.append(.opponentsDrawYouMatch)
    }
    if text.contains("that was put there from their library this turn"), text.contains("onto the battlefield under your control") {
        effects.removeAll { if case .raise = $0 { true } else { false } }
        effects.append(.raiseMilled(cardTypes(text.components(separatedBy: " card in")[0])))
    }
    if let match = QueuePatterns.setBase.first(text), match[1] == match[2] { effects.append(.setBase(Int(match[1]) ?? 0)) }
    if text.contains("reveal cards from the top of your library until you reveal a land card"),
       text.contains("put that card onto the battlefield tapped") {
        effects.append(.revealUntilLand)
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

/// Části nákladu aktivované schopnosti, které obecná gramatika nezná.
func queueCost(_ part: String) -> (costs: [ExtraCost], sacrificeSelf: Bool)? {
    if let match = QueuePatterns.removeKindCounters.first(part), match[2] != "+1/+1" {
        return ([.removeCounters(number(match[1]))], !match[3].isEmpty)
    }
    if let match = QueuePatterns.untapCost.first(part), let filter = permanentFilter(match[2]) {
        return ([.untapTapped(filter, count: number(match[1]))], false)
    }
    return nil
}

extension EngineCard {
    /// Hlavičky spouštěčů z fronty (oběti, žetony položené na bytost, tvoje žetony, útok na tebe, druhé líznutí, velitel).
    mutating func storeQueue(head: String, effects: [Effect]) -> Bool {
        func add(_ event: TriggerEvent) { triggers[event, default: []] += effects }
        switch head {
        case "whenever a +1/+1 counter is put on ~": add(.counterOnSelf)
        case "whenever one or more +1/+1 counters are put on another creature you control": add(.countersOnOther)
        case "whenever you create one or more creature tokens": add(.tokensCreated)
        case "whenever a creature attacks you or a planeswalker you control": add(.attackedYou)
        case "whenever you draw your second card each turn": add(.secondDraw)
        default:
            if let match = QueuePatterns.teamDamage.first(head) {
                teamDamageFilter = match[1]
                add(.teamCombatDamage)
            } else if QueuePatterns.commanderHead.matches(head) {
                var filter = PermanentFilter()
                filter.commander = true
                // „Put a +1/+1 counter on it“: efekt se týká velitele, ne zdroje.
                let onIt = effects.contains { if case .counters(_, .own) = $0 { true } else { false } }
                for event in [Watch.Event.enters, .attacks] {
                    watches.append(Watch(event: event, whose: .you, filter: filter, eventSource: onIt, effects: effects))
                }
            } else {
                return false
            }
        }
        return true
    }

    /// Trvalé věty z fronty (sleva podle síly, žetony daného typu, klon se žetonem, spouštěče seslání podle podtypu).
    mutating func readQueueStatic(_ text: String) -> Bool {
        if text == "whenever one or more creatures attack one of your opponents or a planeswalker they control, those creatures gain menace until end of turn." {
            triggers[.attackersVsOpponents, default: []].append(.menaceToAttackersOfOpponents)
            return true
        }
        if let match = QueuePatterns.chosenTypeWatch.first(text) {
            let effects = parseEffects(match[2])
            guard !effects.isEmpty else { return false }
            var filter = PermanentFilter()
            filter.types = .creature
            filter.subtypes = [chosenTypeMarker]
            for event in match[1].components(separatedBy: " or ") {
                watches.append(Watch(event: event == "enters" ? .enters : .attacks, whose: .you, filter: filter, effects: effects))
            }
            return true
        }
        if let match = QueuePatterns.karoo.first(text) {
            triggers[.etb, default: []].append(.bounceLandOrSacrifice(singular(match[1])))
            return true
        }
        if text == "~ can't attack or block." {
            cantAttackOrBlock = true
            return true
        }
        if text.hasPrefix("~ can't attack unless "), text.hasSuffix(".") {
            var condition = Anthem()
            guard readCondition(String(text.dropFirst("~ can't attack unless ".count).dropLast()), &condition) else { return false }
            attackUnless = condition
            return true
        }
        if let match = QueuePatterns.opponentEndStepMore.first(text) {
            let inner = parseEffects(match[2])
            guard !inner.isEmpty else { return false }
            triggers[.opponentEndStep, default: []].append(.ifActiveHasMore(match[1] == "lands" ? .lands : .creatures, inner))
            return true
        }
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
        if let match = QueuePatterns.enterShieldOrMinus.first(text), let count = match[1].hasPrefix("a") ? 1 : numberWords[match[1]] {
            if match[2] == "shield" { enterShields = count } else if isCreature { enterMinusCounters = count } else { return false }
            return true
        }
        if let match = QueuePatterns.enterKindCounters.first(text), match[2] != "+1/+1", !isCreature {
            enterCounters = .fixed(number(match[1]))
            return true
        }
        if let match = QueuePatterns.selfReductionIf.first(text), let what = countPhrase(match[3]), let atLeast = numberWords[match[2]] {
            selfReduction = .fixed(Int(match[1]) ?? 0, what, atLeast: atLeast)
            return true
        }
        if let match = QueuePatterns.selfReductionControl.first(text), let filter = permanentFilter(match[3]) {
            let atLeast = match[2].hasPrefix("a") && match[2].count <= 2 ? 1 : numberWords[String(match[2].split(separator: " ")[0])]
            guard let atLeast else { return false }
            selfReduction = .fixed(Int(match[1]) ?? 0, .permanents(filter), atLeast: atLeast)
            return true
        }
        if let match = QueuePatterns.selfReductionWhere.first(text), let what = countPhrase(match[1]) ?? countPhrase(match[1].replacingOccurrences(of: "the number of ", with: "")) {
            selfReduction = .counted(what)
            return true
        }
        if QueuePatterns.selfReductionX.matches(text) {
            selfReduction = .counted(.noncreatureArtifactValue)
            return true
        }
        if let match = QueuePatterns.carefulCultivation.first(text) {
            var bonus = attach ?? Attach()
            bonus.power += Int(match[1]) ?? 0
            bonus.toughness += Int(match[2]) ?? 0
            bonus.keywords.formUnion(Abilities.parse(match[3]))
            bonus.mana = manaSymbols(match[4]).map { ManaBit.mask([$0.uppercased()]) }
            attach = bonus
            // Aura sama manu nedává (dává ji bytost, ke které je připojená).
            mana = []
            return true
        }
        if QueuePatterns.sparkDouble.matches(text) {
            clone = .ownCreature
            cloneCounters = 1
            return true
        }
        return false
    }
}

/// „… as long as it's untapped / you control four or more artifacts / you've cast two or more noncreature spells this turn“:
/// podmínku přesune do `condition` a z textu ji odstraní. Neznámou podmínku nechá v textu (věta pak zůstane nepřečtená).
func readAsLongAs(_ text: inout String, _ condition: inout Anthem) {
    let prefix = QueuePatterns.asLongAsPrefix.first(text)
    guard let match = prefix ?? QueuePatterns.asLongAsSuffix.first(text) else { return }
    guard readCondition(match[1], &condition) else { return }
    text = prefix != nil ? String(text.dropFirst(match[0].count)) : QueuePatterns.asLongAsSuffix.replace(text, with: ".")
    // „As long as ~ is equipped, it gets +1/+1“: „it“ je karta sama.
    if prefix != nil && text.hasPrefix("it ") { text = "~ " + text.dropFirst(3) }
}

/// Podmínka věty („it's untapped“, „you control another artifact“, „you control four or more artifacts“,
/// „you've cast two or more noncreature spells this turn“) do `condition`. `false` = neznámá podmínka.
func readCondition(_ clause: String, _ condition: inout Anthem) -> Bool {
    if clause == "it's untapped" || clause == "~ is untapped" {
        condition.untappedOnly = true
    } else if let state = QueuePatterns.sourceState.first(clause) {
        condition.sourceState = SourceState(rawValue: state[1])
    } else if let some = QueuePatterns.controlSome.first(clause), let filter = permanentFilter(some[2]) {
        condition.minCount = .permanents(filter)
        condition.minCountValue = 1
        condition.minCountOthers = some[1] == "another"
    } else if let count = QueuePatterns.controlAtLeast.first(clause),
              let what = countPhrase(count[2] + " you control") ?? permanentFilter(count[2]).map(Count.permanents) {
        condition.minCount = what
        condition.minCountValue = number(count[1])
        if case .permanents(let filter) = what, filter.other { condition.minCountOthers = true }
    } else if let casts = QueuePatterns.castAtLeast.first(clause) {
        condition.minNoncreatureCasts = number(casts[1])
    } else if clause == "you've cast a noncreature spell this turn" {
        condition.minNoncreatureCasts = 1
    } else {
        return false
    }
    return true
}

/// „~ has hexproof“, „~ has double strike“: klíčová slova karty samotné.
func selfKeywords(_ text: String) -> Abilities? {
    guard let match = QueuePatterns.selfKeywords.first(text) else { return nil }
    let keywords = Abilities.parse(match[1])
    return keywords.isEmpty ? nil : keywords
}

/// Počty, které zná jen fronta: „greatest power among creatures you control“, „your devotion to black“ …
func queueCountPhrase(_ text: String) -> Count? {
    switch text {
    case "the greatest power among creatures you control", "greatest power among creatures you control": return .greatestPower
    case "the greatest toughness among creatures you control", "greatest toughness among creatures you control": return .greatestToughness
    case "the total power of creatures you control", "total power of creatures you control": return .totalPower(flyingOnly: false)
    case "the total power of creatures you control with flying": return .totalPower(flyingOnly: true)
    case "the total toughness of creatures you control", "total toughness of creatures you control": return .totalToughness
    default: break
    }
    for (suffix, make) in [(" you control", Count.permanents), (" your opponents control", Count.opponentPermanents),
                           (" on the battlefield", Count.allPermanents)] as [(String, (PermanentFilter) -> Count)] where text.hasSuffix(suffix) {
        var phrase = String(text.dropLast(suffix.count))
        let other = phrase.hasPrefix("other ")
        if other { phrase = String(phrase.dropFirst("other ".count)) }
        guard var filter = permanentFilter(phrase) else { return nil }
        filter.other = other
        return make(filter)
    }
    if text.hasPrefix("your devotion to "), let letter = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"][String(text.dropFirst("your devotion to ".count))] {
        return .devotion(ManaBit.mask([letter]))
    }
    return nil
}

/// Je text jen výčet známých schopností („flying“, „first strike and lifelink“, „trample, haste“)? Prázdný text taky.
func onlyKeywords(_ text: String) -> Bool {
    var rest = text
    for (name, _) in Abilities.names { rest = rest.replacingOccurrences(of: name, with: "") }
    return rest.replacingOccurrences(of: ",", with: " ").split(separator: " ").allSatisfy { $0 == "and" }
}

/// „~ gets +1/+1 and has first strike“: bonus i schopnosti karty samotné.
func selfBonusKeywords(_ text: String) -> (power: Int, toughness: Int, keywords: Abilities)? {
    guard let match = QueuePatterns.selfBonusKeywords.first(text), onlyKeywords(match[3]) else { return nil }
    let keywords = Abilities.parse(match[3])
    return keywords.isEmpty ? nil : (Int(match[1]) ?? 0, Int(match[2]) ?? 0, keywords)
}
