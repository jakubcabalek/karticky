import Foundation

// Boj: kdo smí blokovat, výběr a vyhlášení útoku.

extension EngineGame {
    // MARK: - Boj

    func canBlock(_ blocker: Permanent, _ attacker: Permanent) -> Bool {
        guard blocker.isCreature, !blocker.tapped, !blocker.pacified, !blocker.cantBlock, !blocker.blockLocked else { return false }
        if cards[blocker.card].blocksOnlyFlyers && !attacker.has(.flying) { return false }
        if attacker.has(.unblockable) { return false }
        if attacker.protection & colorsOf(blocker) != 0 { return false }
        if attacker.has(.flying) && !blocker.has(.flying) && !blocker.has(.reach) { return false }
        // Nositele prstenu nemůžou blokovat bytosti s větší silou.
        if isRingBearer(attacker), blocker.power > attacker.power { return false }
        if attacker.has(.smallCantBlock), blocker.power < attacker.power { return false }
        // Únikové schopnosti (CR 702.36, 702.13, 702.118, 702.28, 702.31, 702.14).
        if attacker.has(.fear) && !blocker.types.contains(.artifact) && colorsOf(blocker) & ManaBit.black == 0 { return false }
        if attacker.has(.intimidate) && !blocker.types.contains(.artifact) && colorsOf(blocker) & colorsOf(attacker) == 0 { return false }
        if attacker.has(.skulk) && blocker.power > attacker.power { return false }
        if attacker.has(.shadow) != blocker.has(.shadow) { return false }
        if attacker.has(.horsemanship) && !blocker.has(.horsemanship) { return false }
        if combatRuleHosts && combatRulesForbid(blocker: blocker, attacker: attacker) { return false }
        let walks = cards[attacker.card].landwalk
        if !walks.isEmpty, battlefield.contains(where: { land in
            land.controller == blocker.controller && land.types.contains(.land) && walks.contains(where: cards[land.card].isType)
        }) { return false }
        return true
    }

    /// Zabije `source` v boji `target`? (zranění, deathtouch, indestructible)
    func kills(_ source: Permanent, _ target: Permanent) -> Bool {
        guard source.power > 0, !target.has(.indestructible) else { return false }
        return source.has(.deathtouch) || source.power >= target.toughness - target.damage
    }

    /// Udeří `first` dřív než `second` a zabije ho, takže zranění zpět nedostane?
    func strikesFirst(_ first: Permanent, _ second: Permanent) -> Bool {
        let fast = first.has(.firstStrike) || first.has(.doubleStrike)
        let slow = !second.has(.firstStrike) && !second.has(.doubleStrike)
        return fast && slow && kills(first, second)
    }

    func blockers(of seat: Int, for attacker: Permanent) -> [Permanent] {
        battlefield.filter { $0.controller == seat && canBlock($0, attacker) }
    }

    /// Útok je bezpečný: žádný blok soupeře útočníka nezabije, leda výměnou výhodnou pro útočníka.
    func safeAttack(_ attacker: Permanent, on seat: Int) -> Bool {
        let blockers = blockers(of: seat, for: attacker)
        if attacker.has(.menace) && blockers.count < 2 { return true }
        for blocker in blockers {
            if strikesFirst(attacker, blocker) { continue }
            guard kills(blocker, attacker) else { continue }
            let trade = kills(attacker, blocker) && !strikesFirst(blocker, attacker)
            if !(trade && threat(blocker) >= threat(attacker)) { return false }
        }
        return true
    }

    /// Co dostane bytost, která útočí sama: +1/+1 za každý exalted a bonusy „attacks alone“.
    func aloneBonus(_ seat: Int) -> (power: Int, toughness: Int, keywords: Abilities) {
        var bonus = (power: 0, toughness: 0, keywords: Abilities())
        for permanent in battlefield where permanent.controller == seat {
            let model = cards[permanent.card]
            if permanent.has(.exalted) {
                bonus.power += 1
                bonus.toughness += 1
            }
            bonus.power += model.alonePower
            bonus.toughness += model.aloneToughness
            bonus.keywords.formUnion(model.aloneKeywords)
        }
        return bonus
    }

    /// Zranění, které bytost dá hráči, když útočí sama a projde.
    private func aloneDamage(_ attacker: Permanent, bonus: (power: Int, toughness: Int, keywords: Abilities)) -> Int {
        let power = max(0, attacker.power + bonus.power)
        return power * (attacker.has(.doubleStrike) || bonus.keywords.contains(.doubleStrike) ? 2 : 1)
    }

    func attackPower(_ permanent: Permanent) -> Int {
        max(0, permanent.power) * (permanent.has(.doubleStrike) ? 2 : 1)
    }

    /// CR 700.8: jedna bytost může zastat právě jednu roli. Zkoušíme všechna dosažitelná obsazení čtyř rolí.
    func partySize(_ seat: Int) -> Int {
        let roles = ["cleric", "rogue", "warrior", "wizard"]
        var assignments: Set<Int> = [0]
        for creature in battlefield where creature.controller == seat && creature.isCreature {
            let model = cards[creature.card]
            var next = assignments
            for (role, subtype) in roles.enumerated() where model.isType(subtype) {
                let bit = 1 << role
                for used in assignments where used & bit == 0 {
                    let expanded = used | bit
                    if expanded == 0b1111 { return 4 }
                    next.insert(expanded)
                }
            }
            assignments = next
        }
        return assignments.map(\.nonzeroBitCount).max() ?? 0
    }

    /// Podmínka plné party platí při spuštění i při vyhodnocení (CR 603.4).
    func queuePartyCombat(_ seat: Int) {
        let sources = battlefield.filter { $0.controller == seat && cards[$0.card].partyCombat != nil }
        guard !sources.isEmpty, partySize(seat) == 4 else { return }
        for source in sources {
            switch cards[source.card].partyCombat {
            case .targetCreature:
                let colors = colorsOf(source)
                let eligible = battlefield.filter { partyCombatTarget($0, by: seat, colors: colors) }
                let friendly = eligible.filter { $0.controller == seat }
                let ready = friendly.filter { !$0.tapped && $0.canAct && !$0.has(.defender) && !$0.pacified }
                let best = (ready.isEmpty ? friendly : ready).max(by: { threat($0) < threat($1) })
                if let target = best ?? eligible.min(by: { threat($0) < threat($1) }) {
                    push([.partyCombat(target: target.id, sourceColors: colors)], controller: seat, source: source.id)
                }
            case .team:
                push([.partyCombat(target: nil, sourceColors: colorsOf(source))], controller: seat, source: source.id)
            case nil: break
            }
        }
    }

    private func partyCombatTarget(_ target: Permanent, by seat: Int, colors: ManaMask) -> Bool {
        // CR 702.16b: ochrana platí i vůči vlastním zdrojům, hexproof jen vůči soupeřům.
        guard target.isCreature, !target.has(.shroud), target.protection & colors == 0 else { return false }
        return target.controller == seat || targetable(target, by: seat)
    }

    func resolvePartyCombat(_ seat: Int, target: Int?, colors: ManaMask) {
        guard partySize(seat) == 4 else { return }
        if let target {
            guard let index = index(of: target), partyCombatTarget(battlefield[index], by: seat, colors: colors) else { return }
            if battlefield[index].controller != seat { payWard(seat, target) }
            guard let updated = self.index(of: target) else { return }
            battlefield[updated].tempPower += 1
            battlefield[updated].tempToughness += 1
            battlefield[updated].tempKeywords.insert(.flying)
        } else {
            for index in battlefield.indices where battlefield[index].controller == seat && battlefield[index].isCreature {
                addCounters(index, 1)
                battlefield[index].tempKeywords.insert(.deathtouch)
            }
        }
    }

    func combat(_ seat: Int) {
        queuePartyCombat(seat)
        applyCombatDoubling()
        crewVehicles(seat)
        resolveStack()
        guard !finished, players[seat].alive else { return }
        let ready = battlefield.filter {
            $0.controller == seat && $0.isCreature && !$0.tapped && $0.canAct && !$0.has(.defender) && !$0.pacified && !$0.attackLocked && $0.power > 0
        }
        let others = opponents(of: seat)
        guard !ready.isEmpty, !others.isEmpty else { return }
        var assignment: [(id: Int, defender: Int)] = []

        // 1. Smrtící útok: i když soupeř zablokuje největší útočníky, zbytek ho dorazí.
        var lethal: Int?
        for other in others {
            let blockerCount = battlefield.filter { $0.controller == other && $0.isCreature && !$0.tapped && !$0.pacified }.count
            let powers = ready.map(attackPower).sorted(by: >)
            let through = powers.dropFirst(blockerCount).reduce(0, +)
            let evasive = ready.filter { blockers(of: other, for: $0).isEmpty }.map(attackPower).reduce(0, +)
            if max(through, evasive) >= players[other].life,
               lethal == nil || playerThreat(other) > playerThreat(lethal!) {
                lethal = other
            }
        }
        // 1b. Smrtící útok jedinou bytostí (exalted, Rafiq): bez blokařů, na životy nebo 21 zranění od velitele.
        let bonus = aloneBonus(seat)
        let hasAloneBonus = bonus.power > 0 || !bonus.keywords.isEmpty
        var alone: (id: Int, defender: Int)?
        if lethal == nil && hasAloneBonus {
            for other in others {
                for attacker in ready where blockers(of: other, for: attacker).isEmpty {
                    let damage = aloneDamage(attacker, bonus: bonus)
                    let commander = attacker.commanderSlot.map { players[other].commanderDamage[attacker.owner * 2 + $0] + damage >= 21 } ?? false
                    if damage >= players[other].life || commander { alone = (attacker.id, other) }
                }
            }
        }
        if let lethal {
            assignment = ready.map { ($0.id, lethal) }
        } else if let alone {
            assignment = [alone]
        } else {
            // 2. Jinak každý útočník tam, kde je útok bezpečný: napřed na nejsilnějšího hráče.
            let order = others.sorted { lhs, rhs in
                let left = playerThreat(lhs), right = playerThreat(rhs)
                return left != right ? left > right : players[lhs].life < players[rhs].life
            }
            let myPower = ready.map(attackPower).reduce(0, +)
            for attacker in ready.sorted(by: { $0.power > $1.power }) {
                for other in order {
                    let defense = battlefield.filter { $0.controller == other && $0.isCreature && !$0.tapped }
                        .reduce(0) { $0 + max(0, $1.power) + max(0, $1.toughness) }
                    // Převaha: s víc než dvojnásobkem síly se útočí i přes bloky.
                    if safeAttack(attacker, on: other) || myPower >= 2 * max(1, defense) {
                        assignment.append((attacker.id, other))
                        break
                    }
                }
            }
            // 3. Obrana: když by protiútok nejsilnějšího soupeře byl smrtící, nechat doma blokaře.
            var incoming: [Int] = []
            for other in others {
                let powers = battlefield.filter { $0.controller == other && $0.isCreature && !$0.has(.defender) && !$0.pacified }
                    .map(attackPower).sorted(by: >)
                if powers.reduce(0, +) > incoming.reduce(0, +) { incoming = powers }
            }
            if incoming.reduce(0, +) >= players[seat].life {
                var needed = 0
                var left = incoming.reduce(0, +)
                for power in incoming where left >= players[seat].life {
                    left -= power
                    needed += 1
                }
                func home() -> Int {
                    battlefield.filter { permanent in
                        permanent.controller == seat && permanent.isCreature && !permanent.tapped && !permanent.pacified
                            && (permanent.has(.vigilance) || !assignment.contains { $0.id == permanent.id })
                    }.count
                }
                // Doma zůstanou ti s nejvyšší odolností.
                let byToughness = assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }
                    .filter { !$0.has(.vigilance) }.sorted { $0.toughness > $1.toughness }
                for keeper in byToughness where home() < needed {
                    assignment.removeAll { $0.id == keeper.id }
                }
            }
        }
        // Útok jedinou bytostí s exalted/Rafiqem, když sama projde víc zranění než celý odhadovaný útok.
        var soloOption: [(id: Int, defender: Int)]?
        if alone == nil, lethal == nil, hasAloneBonus {
            let candidates = ready.flatMap { attacker in others.map { (attacker, $0) } }
                .filter { blockers(of: $0.1, for: $0.0).isEmpty || safeAttack($0.0, on: $0.1) }
            if let best = candidates.max(by: { aloneDamage($0.0, bonus: bonus) < aloneDamage($1.0, bonus: bonus) }) {
                soloOption = [(best.0.id, best.1)]
                let together = assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }.map(attackPower).reduce(0, +)
                if aloneDamage(best.0, bonus: bonus) >= together { assignment = soloOption! }
            }
        }
        // Plánování: zkusmo dohrát útok podle odhadu, žádný útok, jen bezpečné útoky a všechno na jednoho.
        lastPlanningScores = []
        if plans(seat) && lethal == nil && alone == nil {
            assignment = chooseAttack(seat, heuristic: assignment, ready: ready, extra: soloOption)
        }
        if pilot != nil { assignment = pilotAttack(seat, ai: assignment, ready: ready, lethal: lethal != nil) }
        let walkers = lethal == nil && alone == nil ? planeswalkerAttacks(assignment) : [:]
        attack(seat, assignment, planeswalkers: walkers)
    }

    /// Část útočníků přesměrovat na soupeřovy planeswalkery, když je jde sundat malou částí útoku
    /// (planeswalker by jinak každý tah přidával hodnotu). Bere nejmenší útočníky, kteří na věrnost stačí.
    func planeswalkerAttacks(_ assignment: [(id: Int, defender: Int)]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        let total = assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }.map(attackPower).reduce(0, +)
        let walkers = battlefield.filter { walker in
            walker.types.contains(.planeswalker) && !walker.isCreature && walker.loyalty > 0
                && assignment.contains { $0.defender == walker.controller }
        }.sorted { threat($0) > threat($1) }
        for walker in walkers {
            let attackers = assignment.filter { $0.defender == walker.controller && result[$0.id] == nil }
                .compactMap { entry in battlefield.first { $0.id == entry.id } }
                .sorted { attackPower($0) < attackPower($1) }
            var chosen: [Int] = []
            var power = 0
            for attacker in attackers where power < walker.loyalty {
                chosen.append(attacker.id)
                power += attackPower(attacker)
            }
            guard power >= walker.loyalty, power <= max(4, total / 2) else { continue }
            for id in chosen { result[id] = walker.id }
        }
        return result
    }

    /// Kandidáti na útok mimo odhad: žádný útok, jen bezpečné útoky a všichni na hlavního soupeře.
    private func chooseAttack(
        _ seat: Int, heuristic: [(id: Int, defender: Int)], ready: [Permanent], extra: [(id: Int, defender: Int)]? = nil
    ) -> [(id: Int, defender: Int)] {
        // Soupeři bez bytostí nemůžou blokovat ani vracet úder: útok všemi je jasná volba.
        let rivalsCreatures = battlefield.contains { $0.isCreature && $0.controller != seat && players[$0.controller].alive }
        if !rivalsCreatures && heuristic.count == ready.count { return heuristic }
        var options = [heuristic]
        func add(_ option: [(id: Int, defender: Int)]) {
            let key = Set(option.map { "\($0.id)>\($0.defender)" })
            if !options.contains(where: { Set($0.map { "\($0.id)>\($0.defender)" }) == key }) { options.append(option) }
        }
        add([])
        add(heuristic.filter { entry in
            ready.first { $0.id == entry.id }.map { safeAttack($0, on: entry.defender) } ?? false
        })
        if let target = preferredOpponent(seat) { add(ready.map { ($0.id, target) }) }
        if let extra { add(extra) }
        guard options.count > 1 else { return heuristic }
        let pick = bestOption(seat, count: options.count) { game, index in
            game.attack(seat, options[index])
            game.finishTurn(seat, from: .postcombatMain)
        }
        return options[pick]
    }

    /// Vyhlásí útok, nechá zablokovat a rozdá zranění.
    /// `planeswalkers`: útočník → id planeswalkera obránce, na kterého útočí (jinak útočí na hráče).
    func attack(_ seat: Int, _ chosen: [(id: Int, defender: Int)], planeswalkers: [Int: Int] = [:]) {
        guard declareAttack(seat, chosen, planeswalkers: planeswalkers) else { return }
        resolveStack()
        guard !finished, players[seat].alive else { return endCombat() }
        blockStep(seat)
        resolveStack()
        castCombatTricks(seat)
        castFogs(attacker: seat)
        breatheFire(seat)
        damageStep(seat)
    }

    /// Vyhlášení útoku; spouštěče zůstanou na zásobníku. `false` = nikdo neútočí.
    func declareAttack(_ seat: Int, _ chosen: [(id: Int, defender: Int)], planeswalkers: [Int: Int] = [:]) -> Bool {
        var assignment = chosen
        let others = opponents(of: seat)
        // Goad: vyprovokované bytosti útočí povinně, a když to jde, ne na toho, kdo je vyprovokoval.
        for creature in battlefield where creature.controller == seat && creature.isCreature {
            guard let goader = creature.goadedBy, !creature.tapped, creature.canAct, !creature.has(.defender), !creature.pacified,
                  !creature.attackLocked else { continue }
            let allowed = others.filter { $0 != goader }
            let current = assignment.first { $0.id == creature.id }?.defender
            if let current, allowed.isEmpty || current != goader { continue }
            let target = allowed.min { players[$0].life < players[$1].life } ?? goader
            assignment.removeAll { $0.id == creature.id }
            assignment.append((creature.id, target))
        }
        // „~ attacks each combat if able“ (CR 508.1d): útočí vždy, když může.
        let forced = combatRuleHosts && forcedToAttack(seat)
        for creature in battlefield where creature.controller == seat && creature.isCreature && (forced || cards[creature.card].mustAttack) {
            guard creature.goadedBy == nil, !creature.tapped, creature.canAct, !creature.has(.defender), !creature.pacified,
                  !creature.attackLocked,
                  !assignment.contains(where: { $0.id == creature.id }),
                  let target = preferredOpponent(seat) ?? others.first else { continue }
            assignment.append((creature.id, target))
        }
        // Propaganda a spol.: za každého útočníka na chráněného hráče se platí; na koho nezbyde mana, neútočí.
        for other in others {
            let tax = battlefield.filter { $0.controller == other }.reduce(0) { $0 + cards[$1.card].attackTax }
            guard tax > 0 else { continue }
            var mine = assignment.filter { $0.defender == other }.compactMap { entry in battlefield.first { $0.id == entry.id } }
                .sorted { $0.power > $1.power }
            let affordable = availableMana(seat).count / tax
            while mine.count > affordable, let dropped = mine.popLast() {
                assignment.removeAll { $0.id == dropped.id }
            }
            if !mine.isEmpty { pay(seat, EngineCost(generic: tax * mine.count)) }
        }
        assignment = applyAttackRules(seat, assignment)
        guard !assignment.isEmpty else { return false }
        players[seat].attackedWithThisTurn += assignment.count

        for entry in assignment {
            guard let index = index(of: entry.id) else { continue }
            battlefield[index].attacking = entry.defender
            battlefield[index].attackingPermanent = planeswalkers[entry.id].flatMap { id in
                battlefield.first { $0.id == id && $0.controller == entry.defender && $0.types.contains(.planeswalker) }?.id
            }
            battlefield[index].blockedBy = []
            battlefield[index].blocked = false
            if !battlefield[index].has(.vigilance) { battlefield[index].tapped = true }
        }
        refreshStatics()
        note(seat, "útočí: " + assignment.map { entry in
            "\(battlefield.first { $0.id == entry.id }.map { cards[$0.card].name } ?? "?") na \(names[entry.defender])"
        }.joined(separator: ", "))
        // Exalted a „attacks alone“ (Rafiq): útočí-li jediná bytost, dostane bonusy.
        if assignment.count == 1, let index = index(of: assignment[0].id) {
            let bonus = aloneBonus(seat)
            battlefield[index].tempPower += bonus.power
            battlefield[index].tempToughness += bonus.toughness
            battlefield[index].tempKeywords.formUnion(bonus.keywords)
        }
        applyAttackKeywords(seat, assignment)
        // Annihilator N: obránce obětuje N permanentů (ty nejméně cenné).
        for entry in assignment {
            guard let attacker = battlefield.first(where: { $0.id == entry.id }) else { continue }
            let count = cards[attacker.card].annihilator
            guard count > 0, players[entry.defender].alive else { continue }
            let victims = battlefield.filter { $0.controller == entry.defender && $0.attachedTo == nil }
                .sorted { threat($0) < threat($1) }.prefix(count).map(\.id)
            for id in victims { sacrifice(id) }
            note(entry.defender, "obětuje \(victims.count) permanentů (annihilator)")
        }
        trigger(.youAttack, of: seat)
        for permanent in battlefield where players[permanent.controller].alive {
            guard let effects = cards[permanent.card].triggers[.attackersVsOpponents],
                  assignment.contains(where: { $0.defender != permanent.controller }) else { continue }
            push(effects, controller: permanent.controller, source: permanent.id)
        }
        for entry in assignment where players[entry.defender].alive {
            trigger(.attackedYou, of: entry.defender)
        }
        batchFired = []
        for entry in assignment {
            guard let attacker = battlefield.first(where: { $0.id == entry.id }) else { continue }
            push(cards[attacker.card].effects(.attack), controller: seat, source: attacker.id)
            // Prsten úrovně 2: když nositel útočí, lízni a odhoď.
            if isRingBearer(attacker, level: 2) { push([.draw(.fixed(1)), .discardSelf(1)], controller: seat, source: attacker.id) }
            for attached in battlefield where attached.attachedTo == attacker.id && attached.controller == seat {
                push(cards[attached.card].effects(.hostAttacks), controller: seat, source: attacker.id)
            }
            watch(.attacks, attacker)
            if !attacker.has(.vigilance) { watch(.becomesTapped, attacker) }
        }
        return true
    }
}
