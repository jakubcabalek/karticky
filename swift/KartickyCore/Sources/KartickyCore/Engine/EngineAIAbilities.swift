import Foundation

// Pilot: aktivované schopnosti, úrovně tříd, suspend a channel.

extension EngineGame {
    /// Vybavení, aktivované schopnosti a planeswalkery po seslání kouzel.
    func useAbilities(_ seat: Int) {
        var rounds = 0
        var acted = true
        while acted && rounds < 12 && !finished && players[seat].alive {
            acted = false
            rounds += 1
            // Bez schopností (vrstva 6) nic neaktivuje.
            for permanent in battlefield where permanent.controller == seat && !permanent.abilitiesLost {
                let model = cards[permanent.card]
                // Vybavení bez nositele na nejlepší bytost.
                if let equip = model.attach?.equip, permanent.attachedTo == nil, !permanent.usedAbility, canPay(seat, equip),
                   let host = battlefield.filter({ $0.controller == seat && $0.isCreature }).max(by: { threat($0) < threat($1) }) {
                    pay(seat, equip)
                    if let index = index(of: permanent.id) {
                        battlefield[index].attachedTo = host.id
                        battlefield[index].usedAbility = true
                    }
                    refreshStatics()
                    acted = true
                    break
                }
                guard !permanent.usedAbility, !model.activated.isEmpty else { continue }
                if let ability = chooseAbility(permanent, model: model, seat: seat) {
                    activate(permanent, ability, seat: seat)
                    acted = true
                    break
                }
            }
        }
    }

    private func chooseAbility(_ permanent: Permanent, model: EngineCard, seat: Int) -> Activated? {
        var best: (ability: Activated, score: Double)?
        for ability in model.activated {
            if let loyalty = ability.loyalty {
                guard permanent.loyalty + loyalty >= 0 else { continue }
                // Planeswalker: schopnost, která něco udělá; při shodě ta, co přidá věrnost.
                let value = (score(ability.effects, seat: seat, x: 0, precombat: true) ?? (ability.effects.isEmpty ? 1 : -1)) + Double(loyalty)
                if value >= 0, best == nil || value > best!.score { best = (ability, value) }
                continue
            }
            if ability.tap && (permanent.tapped || (permanent.isCreature && !permanent.canAct)) { continue }
            // „+1/-1“: nezabít se vlastní schopností.
            if ability.effects.contains(where: { effect in
                if case .pumpSelf(_, .fixed(let toughness), _) = effect { return toughness < 0 && permanent.toughness + toughness - permanent.damage <= 0 }
                return false
            }) { continue }
            if let limit = ability.limit, !allows(limit, seat: seat) { continue }
            if ability.effects == [.playHidden] {
                // Hideaway: hodnota je ukrytá karta (jen tenhle permanent ví, která to je).
                guard let hidden = permanent.hidden, canPay(seat, ability.cost, excluding: ability.tap ? permanent.id : nil) else { continue }
                let value = cards[hidden].isLand ? 15 : 30 + 10 * Double(cards[hidden].manaValue)
                if best == nil || value > best!.score { best = (ability, value) }
                continue
            }
            if (ability.sacrifice || ability.extra.contains(.exileSelf)) && threat(permanent) > 3 { continue }
            guard let penalty = extraPenalty(ability.extra, seat: seat, source: permanent) else { continue }
            if case .animate(let power, _, _)? = ability.effects.first {
                // Manland: oživit jen před útokem a zaplatit z jiných zdrojů než ze sebe.
                guard ability.effects.count == 1, let value = animateValue(permanent, power: power),
                      canPay(seat, ability.cost, excluding: permanent.id) else { continue }
                if best == nil || value > best!.score { best = (ability, value) }
                continue
            }
            // Zdroj s {T} v nákladu nemůže zároveň tapnout pro manu na tutéž schopnost.
            let excludedSource = ability.tap ? permanent.id : nil
            let x = ability.cost.hasX ? availableMana(seat, excluding: excludedSource).count - ability.cost.total : 0
            if ability.cost.hasX && x < 1 { continue }
            guard canPay(seat, ability.cost, extra: x, excluding: excludedSource),
                  var raw = score(ability.effects, seat: seat, x: x, precombat: true)
            else { continue }
            if let bonus = growthBonus(ability.effects, permanent: permanent, model: model, seat: seat, x: x) {
                raw += bonus
            } else {
                continue
            }
            guard raw - penalty >= 20 else { continue }
            let value = raw - penalty
            if best == nil || value > best!.score { best = (ability, value) }
        }
        return best?.ability
    }

    /// Podmínka „activate only if …“ (CR 602.5b) teď platí.
    func allows(_ limit: ActivationLimit, seat: Int) -> Bool {
        switch limit {
        case .controls(let filter, let minimum, let maximum):
            let count = battlefield.filter { $0.controller == seat && matches(filter, $0) }.count
            return count >= minimum && count <= (maximum ?? .max)
        case .totalPower(let minimum):
            return battlefield.filter { $0.controller == seat && $0.isCreature }.reduce(0) { $0 + max(0, $1.power) } >= minimum
        case .opponentDealtDamage(let minimum):
            return opponents(of: seat).contains { players[$0].damagedThisTurn >= minimum }
        case .attackedWith(let minimum):
            return players[seat].attackedWithThisTurn >= minimum
        case .opponentControls(let filter, let minimum):
            return opponents(of: seat).contains { other in battlefield.filter { $0.controller == other && matches(filter, $0) }.count >= minimum }
        case .opponentMoreLands:
            let lands = { (player: Int) in self.battlefield.filter { $0.controller == player && $0.types.contains(.land) }.count }
            return opponents(of: seat).contains { lands($0) > lands(seat) }
        case .graveyardCards(let minimum, let types, let opponent):
            let fits = { (card: Int) in types.isEmpty || !self.cards[card].typesInGraveyard.intersection(types).isEmpty }
            let seats = opponent ? opponents(of: seat) : [seat]
            return seats.contains { players[$0].graveyard.filter(fits).count >= minimum }
        case .graveyardCardTypes(let minimum):
            let types = players[seat].graveyard.reduce(CardTypes()) { $0.union(cards[$1].typesInGraveyard) }
            return types.rawValue.nonzeroBitCount >= minimum
        case .lifeAtLeast(let minimum):
            return players[seat].life >= minimum
        case .lifeAboveStart(let above):
            return players[seat].life >= startingLife + above
        case .opponentLifeAtMost(let maximum):
            return opponents(of: seat).contains { players[$0].life <= maximum }
        case .emptyHand:
            return players[seat].hand.isEmpty
        case .cardsInHand(let minimum, let maximum):
            let count = players[seat].hand.count
            return count >= (minimum ?? 0) && count <= (maximum ?? Int.max)
        case .spellsCast(let minimum):
            return players[seat].castThisTurn.count >= minimum
        case .createdToken:
            return players[seat].createdTokenThisTurn
        case .controlsCommander:
            return battlefield.contains { $0.controller == seat && $0.commanderSlot != nil }
        case .monarch:
            return monarch == seat
        case .sameNameLands(let minimum):
            let names = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.map { cards[$0.card].name }
            return Dictionary(grouping: names, by: { $0 }).values.contains { $0.count >= minimum }
        case .mainPhase:
            return true
        }
    }

    /// Monstrosity a adapt: `nil`, když by nic neudělaly (už monstrózní / už má žetony +1/+1), jinak hodnota
    /// spouštěče „when ~ becomes monstrous“ (s X = N).
    private func growthBonus(_ effects: [Effect], permanent: Permanent, model: EngineCard, seat: Int, x: Int) -> Double? {
        var bonus = 0.0
        for effect in effects {
            switch effect {
            case .monstrosity(let count):
                if permanent.monstrous { return nil }
                let added = count.isX ? x : amountValue(count, x: x, controller: seat)
                bonus += score(model.effects(.becomesMonstrous), seat: seat, x: added, precombat: true) ?? 0
            case .adapt:
                if permanent.counters > 0 { return nil }
            case .transform:
                // Zpátky na přední stranu ani na slabší druhou stranu ne.
                let front = cards[permanent.printed ?? permanent.card]
                guard !permanent.transformed, let back = front.back else { return nil }
                let gain = Double(back.power + back.toughness - front.power - front.toughness) + 3 * (back.value - front.value)
                if gain < 0 { return nil }
            case .levelUp:
                // Vyplatí se, jen když další pás (nová síla a schopnosti) je nejvýš tři úrovně daleko.
                let base = cards[permanent.printed ?? permanent.card]
                let level = permanent.named["level"] ?? 0
                guard let next = base.levelBands.first(where: { $0.minimum > level }) else { return nil }
                let distance = next.minimum - level
                if distance > 3 { return nil }
                bonus += 35 - 5 * Double(distance - 1)
            default:
                break
            }
        }
        return bonus
    }

    /// Class (CR 716.2a): další úroveň jako sorcery, když na ni po kouzlech zbývá mana.
    func levelClasses(_ seat: Int) {
        for permanent in battlefield where permanent.controller == seat {
            let base = cards[permanent.printed ?? permanent.card]
            guard let next = base.classLevels.first(where: { $0.level == permanent.classLevel + 1 }),
                  canPay(seat, next.cost) else { continue }
            gainClassLevel(permanent.id)
        }
    }

    /// Suspend (CR 702.62): karty, které jinak seslat nejde nebo jsou daleko nad manou, když je na suspend mana.
    func suspendCards(_ seat: Int) {
        var index = 0
        while index < players[seat].hand.count, !finished, players[seat].alive {
            let model = cards[players[seat].hand[index]]
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            guard let suspend = model.suspend, model.noManaCost || model.manaValue > lands + 2, canPay(seat, suspend.cost),
                  suspendCard(seat, handIndex: index) else { index += 1; continue }
        }
    }

    /// Channel (CR 207.2c): odhoď kartu z ruky za její schopnost, když se vyplatí. Země jen při dostatku zemí,
    /// ostatní karty, které AI v této fázi neseslala, když efekt teď za něco stojí.
    func channelCards(_ seat: Int) {
        var index = 0
        while index < players[seat].hand.count, !finished, players[seat].alive {
            let card = players[seat].hand[index]
            let model = cards[card]
            guard let ability = model.channel.first else { index += 1; continue }
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            let landsInHand = players[seat].hand.filter { cards[$0].isLand }.count
            let x = ability.cost.hasX ? availableMana(seat).count - ability.cost.total : 0
            guard !ability.cost.hasX || x >= 1, canPay(seat, ability.cost, extra: x),
                  let penalty = extraPenalty(ability.extra, seat: seat, source: nil),
                  let raw = score(ability.effects, seat: seat, x: x, precombat: true)
            else { index += 1; continue }
            // Země je cennější na bojišti, dokud jich hráč nemá dost (nebo jich nemá víc v ruce).
            let wanted = model.isLand ? lands >= 6 || (lands >= 4 && landsInHand >= 2) : raw - penalty >= 40
            guard wanted, raw - penalty >= 20, pay(seat, ability.cost, extra: x) else { index += 1; continue }
            players[seat].hand.remove(at: index)
            players[seat].graveyard.append(card)
            note(seat, "channel: odhazuje \(model.name)")
            payExtra(ability.extra, seat: seat, source: nil)
            push(ability.effects, controller: seat, source: nil, x: x)
            resolveStack()
        }
    }

    private func activate(_ permanent: Permanent, _ ability: Activated, seat: Int) {
        guard let index = index(of: permanent.id) else { return }
        var x = 0
        if let loyalty = ability.loyalty {
            battlefield[index].loyalty += loyalty
        } else {
            let animates = ability.effects.contains { if case .animate = $0 { true } else { false } }
            let excludedSource = ability.tap || animates ? permanent.id : nil
            x = ability.cost.hasX ? availableMana(seat, excluding: excludedSource).count - ability.cost.total : 0
            guard pay(seat, ability.cost, extra: x, excluding: excludedSource) else { return }
        }
        if let index = self.index(of: permanent.id) {
            battlefield[index].usedAbility = true
            if ability.tap { battlefield[index].tapped = true }
        }
        note(seat, "aktivuje \(cards[permanent.card].name)")
        payExtra(ability.extra, seat: seat, source: permanent.id)
        if ability.tap { watch(.becomesTapped, permanent) }
        let leaves = ability.sacrifice || ability.extra.contains(.exileSelf)
        let source: Int? = leaves ? nil : permanent.id
        if ability.sacrifice { sacrifice(permanent.id) } else if ability.extra.contains(.exileSelf) { remove(permanent.id, to: .exile) }
        push(ability.effects, controller: seat, source: source, x: x)
        resolveStack()
    }
}
