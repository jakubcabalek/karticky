import Foundation

// Pilot: kdy a čím přebít soupeřovo kouzlo.

extension EngineGame {
    // MARK: - Protikouzla

    /// Kdo a čím odpoví na kouzlo navrchu zásobníku (`nil` = nikdo).
    /// Kopie vlastního kouzla z ruky (Reverberate, Twincast): když se kouzlo vyplatí zdvojit a na kopii je mana.
    func copyResponse(to item: StackItem) -> (handIndex: Int, mode: Int)? {
        guard let card = item.card, !cards[card].types.isDisjoint(with: [.instant, .sorcery]) else { return nil }
        let seat = item.controller
        // Kopírovací kouzlo samo se nekopíruje (jinak by se AI zacyklila).
        if item.effects.contains(where: { if case .copySpell = $0 { true } else { false } }) { return nil }
        guard let worth = score(item.effects, seat: seat, x: item.x, precombat: true), worth >= 40 else { return nil }
        for (handIndex, candidate) in players[seat].hand.enumerated() {
            let model = cards[candidate]
            guard model.instantSpeed,
                  let mode = model.modes.firstIndex(where: { $0.contains(.copySpell(1, own: true)) || $0.contains(.copySpell(2, own: true)) }),
                  canPay(seat, spellCost(seat, candidate, fromHand: true))
            else { continue }
            return (handIndex, mode)
        }
        return nil
    }

    func counterResponse(to item: StackItem) -> (seat: Int, handIndex: Int, alternative: Bool)? {
        guard let card = item.card else { return nil }
        let spell = cards[card]
        if spell.uncounterable { return nil }
        var seat = item.controller
        for _ in 1..<players.count {
            seat = (seat + 1) % players.count
            guard players[seat].alive, seat != item.controller else { continue }
            guard let (handIndex, alternative) = counterInHand(seat, against: spell, controller: item.controller) else { continue }
            var respond = worthCountering(item, spell: spell, by: seat)
            if pilot != nil { respond = pilotCounter(seat, item: item, handIndex: handIndex, ai: respond) }
            if respond { return (seat, handIndex, alternative) }
            if item.counterTarget == nil {
                note(seat, "má \(cards[players[seat].hand[handIndex]].name), ale na \(spell.name) ho šetří")
            }
        }
        return nil
    }

    private func counterInHand(_ seat: Int, against spell: EngineCard, controller: Int) -> (Int, Bool)? {
        for (index, card) in players[seat].hand.enumerated() {
            guard let spec = cards[card].counter else { continue }
            if !spec.only.isEmpty && spec.only.isDisjoint(with: spell.types) { continue }
            if !spec.except.isDisjoint(with: spell.types) { continue }
            if let price = spec.unlessPays, availableMana(controller).count >= price { continue }
            if canPay(seat, spellCost(seat, card, fromHand: true)) { return (index, false) }
            // Force of Will: alternativní cena, když na manu nestačí (ve svém tahu jen bez podmínky „not your turn“).
            if let alt = cards[card].altCost, !(alt.notYourTurn && seat == active), canPay(seat, alt.cost),
               extraPenalty(alt.extra, seat: seat, source: nil, inHand: true) != nil {
                return (index, true)
            }
        }
        return nil
    }

    private func worthCountering(_ item: StackItem, spell: EngineCard, by seat: Int) -> Bool {
        // Protikouzlo na moje kouzlo: bránit ho.
        if let target = item.counterTarget, let mine = stack.first(where: { $0.uid == target }) {
            return mine.controller == seat
        }
        if item.counterTarget != nil { return false }
        return counterValue(item, spell: spell, by: seat) >= counterThreshold(seat, caster: item.controller)
    }

    /// Jak moc kouzlo stojí za zrušení (porovnává se s `counterThreshold`).
    func counterValue(_ item: StackItem, spell: EngineCard, by seat: Int) -> Double {
        var value = spell.value + 0.8 * Double(spell.manaValue + item.x)
        if spell.isCreature { value += 0.2 * Double(spell.power) }
        if players[item.controller].combos.contains(where: { $0.contains(item.card ?? -1) }) { value += 10 }
        if item.commanderSlot != nil { value += 1.5 }
        for effect in item.effects {
            switch effect {
            case .destroyAll(let filter, _, _), .bounceAll(let filter, _):
                // Plošné ničení vadí tomu, kdo má nejvíc na stole.
                let mine = boardValue(seat, filter: filter)
                if mine >= 8 && opponents(of: seat).allSatisfy({ boardValue($0, filter: filter) <= mine }) { value += 8 }
            case .damageAllCreatures, .weakenAll:
                if boardValue(seat, filter: .creature) >= 10 { value += 5 }
            case .extraTurn, .massReanimate, .livingDeath: value += 6
            case .tutor: value += 2
            default: break
            }
        }
        return value
    }

    /// Jak silné kouzlo musí být, aby si na něj hráč protikouzlo nešetřil. Protikouzlo je vzácné:
    /// drží se na bomby, kombinace, plošné ničení a velitele, ne na první kouzlo, na které je mana.
    func counterThreshold(_ seat: Int, caster: Int) -> Double {
        var threshold = 6.5
        // Duel: soupeř je jen jeden a kontrolní balíček s 60 kartami má protikouzel hodně, šetřit je na bombu
        // znamená nechat projít planeswalkery a vytěžování karet a hru nedohrát (Azorius proti Dimiru).
        if players.count == 2 { threshold -= 2 }
        // Víc protikouzel v ruce: jedno si může dovolit utratit dřív.
        let counters = players[seat].hand.filter { cards[$0].counter != nil }.count
        threshold -= 1.0 * Double(min(2, max(0, counters - 1)))
        // U stolu víc hráčů: kouzlo hráče, který není největší hrozbou, nechá řešit ostatní.
        let rivals = opponents(of: seat)
        if rivals.count > 1, let leader = rivals.max(by: { playerThreat($0) < playerThreat($1) }), leader != caster,
           playerThreat(leader) > playerThreat(caster) + 4 {
            threshold += 1.5
        }
        // Málo životů: každá hrozba je vážnější.
        if players[seat].life <= 10 { threshold -= 1.5 }
        return threshold
    }
}
