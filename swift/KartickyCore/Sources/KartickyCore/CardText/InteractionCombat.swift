import Foundation

// Souboj dvou bytostí: kdo koho smí blokovat a kdo přežije.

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
