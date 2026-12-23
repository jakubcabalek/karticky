import Foundation

// Hlavičky spouštěčů a aktivované schopnosti: cena, podmínky a kolikrát za tah.

/// Obecná hlavička spouštěče: „whenever [~ or] [a / an / another / one or more] [other] [druh] [you control / an opponent controls] [udělá]“.
func watchHead(_ head: String) -> Watch? {
    if head == "whenever ~ becomes tapped" || head == "whenever ~ attacks or becomes tapped" {
        return Watch(event: .becomesTapped, selfOnly: true, effects: [])
    }
    if let match = Patterns.sacrificeHead.first(head), var filter = permanentFilter(match[4]) {
        filter.other = match[2] == "another " || !match[3].isEmpty
        let whose: Watch.Whose = match[1] == "you" ? .you : match[1] == "an opponent" ? .opponent : .any
        return Watch(event: .sacrificed, whose: whose, filter: filter, batch: match[2] == "one or more ", effects: [])
    }
    // „… with mana value 4 or greater enters“: podmínka na hodnotu, zbytek jako obvykle.
    var head = head
    var minValue: Int?
    if let range = head.range(of: #" with mana value (\d+) or greater"#, options: .regularExpression) {
        minValue = Int(head[range].filter(\.isNumber))
        head.removeSubrange(range)
    }
    var maxValue: Int?
    if let range = head.range(of: #" with mana value (\d+) or less"#, options: .regularExpression) {
        maxValue = Int(head[range].filter(\.isNumber))
        head.removeSubrange(range)
    }
    guard let match = Patterns.watchHead.first(head) else { return nil }
    let event: Watch.Event
    switch match[8] {
    case "enters", "enter": event = .enters
    case "dies", "die", "is put into a graveyard from the battlefield", "are put into a graveyard from the battlefield": event = .dies
    case "attacks", "attack": event = .attacks
    case "becomes tapped", "become tapped": event = .becomesTapped
    case "leaves the battlefield", "leave the battlefield": event = .leaves
    default: return nil
    }
    guard var filter = permanentFilter(match[4]) else { return nil }
    filter.minValue = minValue
    filter.maxValue = maxValue
    filter.other = match[2] == "another" || !match[3].isEmpty || !match[1].isEmpty
    if let minimum = Int(match[7]) { filter.minValue = minimum }
    if match[6].contains("counter") { filter.countersOnly = true }
    if (match[8] == "dies" || match[8] == "die") && filter.types.isEmpty && filter.subtypes.isEmpty { filter.types = .creature }
    let batch = match[2] == "one or more"
    var whose: Watch.Whose = .any
    switch match[5] + match[9] {
    case "you control", "your": whose = .you
    case "an opponent controls", "your opponents control", "you don't control", "an opponent's": whose = .opponent
    case "": whose = .any
    default: return nil
    }
    return Watch(event: event, whose: whose, filter: filter, batch: batch, effects: [])
}

/// Odtrhne větu „Activate only …“ (CR 602.5b) od efektu. `nil` = podmínka, kterou engine neumí ověřit (schopnost se pak
/// nečte, aby ji AI nepoužívala, kdy nesmí).
func activationLimit(_ body: String) -> (String, ActivationLimit?)? {
    guard let range = body.range(of: "activate only ") else { return (body, nil) }
    let effect = String(body[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
    let rest = String(body[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    var limit: ActivationLimit?
    for part in rest.components(separatedBy: " and ") where !part.isEmpty {
        let clause = part.hasPrefix("only ") ? String(part.dropFirst(5)) : part
        switch clause {
        case "as a sorcery", "once each turn", "during your turn", "once":
            continue
        default:
            guard clause.hasPrefix("if "), limit == nil, let condition = activationCondition(String(clause.dropFirst(3))) else { return nil }
            limit = condition
        }
    }
    return (effect, limit)
}

/// Podmínka za „if“ (CR 602.5b), kterou engine umí ověřit; `nil` = neumí.
func activationCondition(_ condition: String) -> ActivationLimit? {
    if let match = Patterns.limitPower.first(condition) {
        return .totalPower(Int(match[1]) ?? 1)
    }
    if let match = Patterns.limitOpponentDamage.first(condition) {
        return .opponentDealtDamage(number(match[1]))
    }
    if let match = Patterns.limitAttackedWith.first(condition) {
        return .attackedWith(number(match[1]))
    }
    if let match = Patterns.limitControls.first(condition), let filter = permanentFilter(match[2]) {
        let count = match[1]
        return count == "no" ? .controls(filter, minimum: 0, maximum: 0)
            : .controls(filter, minimum: ["a", "an"].contains(count) ? 1 : number(count), maximum: nil)
    }
    if let match = Patterns.condOpponentControls.first(condition), let filter = permanentFilter(match[2]) {
        return .opponentControls(filter, minimum: ["a", "an"].contains(match[1]) ? 1 : number(match[1]))
    }
    if let match = Patterns.condGraveyard.first(condition) {
        let kind = match[2].trimmingCharacters(in: .whitespaces)
        let types: CardTypes
        switch kind {
        case "": types = []
        case "instant and/or sorcery": types = [.instant, .sorcery]
        default:
            guard let parsed = Optional(cardTypes(kind)), !parsed.isEmpty else { return nil }
            types = parsed
        }
        return .graveyardCards(minimum: number(match[1]), types: types, opponent: false)
    }
    if let match = Patterns.condOpponentGraveyard.first(condition) {
        return .graveyardCards(minimum: number(match[1]), types: [], opponent: true)
    }
    if let match = Patterns.condGraveyardTypes.first(condition) { return .graveyardCardTypes(number(match[1])) }
    if let match = Patterns.condLife.first(condition) { return .lifeAtLeast(number(match[1])) }
    if let match = Patterns.condHand.first(condition), let count = numberWords[match[1]] {
        return match[2] == "more" ? .cardsInHand(minimum: count, maximum: nil) : .cardsInHand(minimum: nil, maximum: count)
    }
    if let match = Patterns.condLifeAbove.first(condition) { return .lifeAboveStart(number(match[1])) }
    if let match = Patterns.condOpponentLife.first(condition) { return .opponentLifeAtMost(number(match[1])) }
    if let match = Patterns.condSpellsCast.first(condition) { return .spellsCast(number(match[1])) }
    if let match = Patterns.condSameName.first(condition) { return .sameNameLands(number(match[1])) }
    switch condition {
    case "you attacked this turn", "you attacked with a creature this turn": return .attackedWith(1)
    case "an opponent controls more lands than you": return .opponentMoreLands
    case "you have no cards in hand": return .emptyHand
    case "you created a token this turn": return .createdToken
    case "you control your commander": return .controlsCommander
    case "you're the monarch", "you are the monarch": return .monarch
    case "you cast ~ during your main phase", "you cast this spell during your main phase": return .mainPhase
    default: return nil
    }
}

/// Náklad aktivované schopnosti po částech oddělených čárkou; `nil` = některé části engine nerozumí.
func activationCost(_ text: String) -> Activated? {
    var ability = Activated(effects: [])
    var mana = ""
    for raw in text.components(separatedBy: ", ") {
        let part = raw.trimmingCharacters(in: .whitespaces)
        if part.hasPrefix("{"), part.hasSuffix("}") {
            ability.tap = ability.tap || part.contains("{t}")
            mana += part.replacingOccurrences(of: "{t}", with: "")
            // Jiné symboly než mana ({q}, {e}) engine neumí zaplatit.
            if part.contains("{q}") || part.contains("{e}") { return nil }
        } else if let energy = Patterns.energyCost.first(part) {
            ability.extra.append(.payEnergy(energy[1].isEmpty ? number(energy[2]) : energy[1].components(separatedBy: "{e}").count - 1))
        } else if part == "sacrifice ~" {
            ability.sacrifice = true
        } else if part == "exile ~" {
            ability.extra.append(.exileSelf)
        } else if part == "pay life equal to the number of colors in your commanders' color identity" {
            ability.extra.append(.payLifeByCommanderColors)
        } else if let life = Patterns.lifeCost.first(part) {
            ability.extra.append(.payLife(Int(life[1]) ?? 1))
        } else if part == "discard a card" {
            ability.extra.append(.discard(1))
        } else if part == "discard a land card" || part == "discard a creature card" || part == "discard an artifact card" {
            ability.extra.append(.discardKind(part.contains("land") ? .land : part.contains("creature") ? .creature : .artifact))
        } else if part == "discard two cards" || part == "discard three cards" {
            ability.extra.append(.discard(part == "discard two cards" ? 2 : 3))
        } else if let named = Patterns.namedCost.first(part) {
            ability.extra.append(.removeNamed(named[2], number(named[1])))
            if !named[3].isEmpty { ability.sacrifice = true }
        } else if let counters = Patterns.counterCost.first(part) {
            ability.extra.append(.removeCounters(number(counters[1])))
        } else if let match = Patterns.sacrificeCost.first(part), var filter = permanentFilter(match[3]) {
            filter.other = !match[2].isEmpty
            ability.extra.append(.sacrifice(filter, count: number(match[1])))
        } else if let match = Patterns.tapCost.first(part), var filter = permanentFilter(match[2]) {
            filter.other = true
            ability.extra.append(.tapUntapped(filter, count: number(match[1])))
        } else if let extra = queueCost(part) {
            ability.extra += extra.costs
            if extra.sacrificeSelf { ability.sacrifice = true }
        } else {
            return nil
        }
    }
    ability.cost = EngineCost(mana)
    return ability
}
