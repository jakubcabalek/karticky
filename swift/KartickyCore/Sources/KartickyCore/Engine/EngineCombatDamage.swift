import Foundation

// Boj: bloky, zranění a konec boje.

extension EngineGame {
    /// Bloky a spouštěče na blokování (po vyhodnocení spouštěčů útoku); spouštěče bloků zůstanou na zásobníku.
    func blockStep(_ seat: Int) {
        if aims == nil { castProtectionBeforeBlocks(seat) }
        if scriptedBlocks == nil { respondToAttack(seat) }
        if let scripted = scriptedBlocks {
            for pair in scripted {
                guard let index = index(of: pair.attacker), battlefield[index].attacking != nil,
                      battlefield.contains(where: { $0.id == pair.blocker }) else { continue }
                battlefield[index].blockedBy.append(pair.blocker)
                battlefield[index].blocked = true
            }
        } else {
            for defender in opponents(of: seat) {
                declareBlocks(defender)
            }
        }
        lastBlocks = battlefield.filter { $0.attacking != nil }.flatMap { attacker in attacker.blockedBy.map { (attacker.id, $0) } }
        // „Whenever ~ blocks“ / „whenever ~ becomes blocked“ (jednou za útok, CR 509.3c/d).
        for attacker in battlefield where attacker.attacking != nil && !attacker.blockedBy.isEmpty {
            if let effects = cards[attacker.card].triggers[.becomesBlocked] { push(effects, controller: attacker.controller, source: attacker.id) }
            for id in attacker.blockedBy {
                guard let blocker = battlefield.first(where: { $0.id == id }), let effects = cards[blocker.card].triggers[.blocks] else { continue }
                push(effects, controller: blocker.controller, source: blocker.id)
            }
        }
        applyAfflict()
    }

    /// Bojové zranění (first strike a běžné) a konec boje.
    func damageStep(_ seat: Int) {
        let blockerIds = Set(battlefield.flatMap(\.blockedBy))
        let strikers = battlefield.filter { $0.attacking != nil || blockerIds.contains($0.id) }
        if strikers.contains(where: { $0.has(.firstStrike) || $0.has(.doubleStrike) }) {
            combatDamage(first: true)
        }
        if !finished { combatDamage(first: false) }
        endCombat()
    }

    /// Firebreathing po blokování: zbylá mana do síly neblokovaných útočníků (a do zabití jediného blokaře).
    func breatheFire(_ seat: Int) {
        for attacker in battlefield where attacker.controller == seat && attacker.attacking != nil {
            guard let cost = cards[attacker.card].firebreathing else { continue }
            var target = Int.max
            if !attacker.blockedBy.isEmpty && !attacker.has(.trample) {
                guard attacker.blockedBy.count == 1, let blocker = battlefield.first(where: { $0.id == attacker.blockedBy[0] }),
                      !attacker.has(.deathtouch) else { continue }
                target = max(0, blocker.toughness - blocker.damage)
                // Jen když na zabití blokaře mana opravdu stačí.
                guard availableMana(seat).count >= (target - attacker.power) * max(1, cost.total) else { continue }
            }
            var pumps = 0
            while pumps < 20, let before = index(of: attacker.id), battlefield[before].power < target, pay(seat, cost) {
                // Placení může obětovat poklad, a tím posunout pořadí permanentů: index se hledá znovu.
                guard let index = index(of: attacker.id) else { break }
                battlefield[index].tempPower += 1
                pumps += 1
            }
            if pumps > 0 { note(seat, "\(cards[attacker.card].name) +\(pumps)/+0 (firebreathing)") }
        }
    }

    /// Pořadí blokařů pro zranění: napřed ti nejcennější, které útočník opravdu zabije, pak ostatní.
    private func damageOrder(_ attacker: Permanent, _ blockers: [Permanent]) -> [Permanent] {
        guard blockers.count > 1 else { return blockers }
        var budget = attacker.power
        var killed: [Permanent] = []
        var rest: [Permanent] = []
        for blocker in blockers.sorted(by: { threat($0) > threat($1) }) {
            let need = attacker.has(.deathtouch) ? 1 : max(1, blocker.toughness - blocker.damage)
            if need <= budget && !blocker.has(.indestructible) {
                killed.append(blocker)
                budget -= need
            } else {
                rest.append(blocker)
            }
        }
        return killed + rest
    }

    private func groupMatches(_ filter: String?, _ creature: Permanent) -> Bool {
        guard let filter else { return true }
        let model = cards[creature.card]
        switch filter {
        case "artifact": return creature.types.contains(.artifact)
        case "colorless": return model.cost.colored.isEmpty
        default: return model.subtypes.contains(filter)
        }
    }

    func endCombat() {
        exileCombatTokens()
        // Prsten úrovně 3: kdo zablokoval nositele, na konci boje tu bytost obětuje.
        var sacrificed: [Int] = []
        for attacker in battlefield where attacker.attacking != nil && isRingBearer(attacker, level: 3) {
            sacrificed += attacker.blockedBy
        }
        for id in sacrificed where index(of: id) != nil {
            if let blocker = battlefield.first(where: { $0.id == id }) { note(blocker.controller, "obětuje \(cards[blocker.card].name) (Prsten)") }
            sacrifice(id)
        }
        for index in battlefield.indices {
            battlefield[index].attacking = nil
            battlefield[index].blockedBy = []
            battlefield[index].blocked = false
        }
        refreshStatics()
    }

    /// CR 702.2c, 702.19b: započítá se označené zranění; zbývající smrtelné zranění může deathtouch snížit na 1.
    private func remainingLethalDamage(on blocker: Permanent, from attacker: Permanent) -> Int {
        let remaining = max(0, blocker.toughness - blocker.damage)
        return attacker.has(.deathtouch) ? min(1, remaining) : remaining
    }

    /// Zranění, které hráči projde při současných blocích.
    private func unblockedDamage(to seat: Int) -> Int {
        var total = 0
        for attacker in battlefield where attacker.attacking == seat {
            if !attacker.blocked {
                total += attackPower(attacker)
            } else if attacker.has(.trample) {
                let absorbed = attacker.blockedBy.compactMap { id in battlefield.first { $0.id == id } }
                    .reduce(0) { $0 + remainingLethalDamage(on: $1, from: attacker) }
                total += max(0, attackPower(attacker) - absorbed)
            }
        }
        return total
    }

    private func commanderLethal(to seat: Int) -> Int? {
        for attacker in battlefield where attacker.attacking == seat && attacker.blockedBy.isEmpty {
            guard let slot = attacker.commanderSlot else { continue }
            if players[seat].commanderDamage[attacker.owner * 2 + slot] + attackPower(attacker) >= 21 { return attacker.id }
        }
        return nil
    }

    private func declareBlocks(_ seat: Int) {
        let attackers = battlefield.filter { $0.attacking == seat }.sorted { threat($0) > threat($1) }
        guard !attackers.isEmpty else { return }
        var used = Set<Int>()
        var pairs: [(attacker: Int, blocker: Int)] = []
        let blockLimit = combatLimit(attack: false)
        func free(for attacker: Permanent) -> [Permanent] {
            if let blockLimit, used.count >= blockLimit { return [] }
            return blockers(of: seat, for: attacker).filter { !used.contains($0.id) }
        }
        func block(_ attacker: Permanent, with blocker: Permanent) {
            if let blockLimit, used.count >= blockLimit { return }
            used.insert(blocker.id)
            pairs.append((attacker.id, blocker.id))
            if pilot == nil { note(seat, "blokuje \(cards[attacker.card].name) bytostí \(cards[blocker.card].name)") }
            if let index = index(of: attacker.id) {
                battlefield[index].blockedBy.append(blocker.id)
                battlefield[index].blocked = true
            }
        }
        // 1. Výhodné bloky: zabít a přežít, ustát, nebo výměna za cennějšího útočníka.
        for attacker in attackers where !attacker.has(.menace) {
            let candidates = free(for: attacker)
            let winners = candidates.filter { blocker in
                (kills(blocker, attacker) && !strikesFirst(attacker, blocker)) && (!kills(attacker, blocker) || strikesFirst(blocker, attacker))
            }
            if let pick = winners.min(by: { threat($0) < threat($1) }) {
                block(attacker, with: pick)
                continue
            }
            let walls = candidates.filter { !kills(attacker, $0) }
            if attacker.power >= 2, let pick = walls.min(by: { threat($0) < threat($1) }) {
                block(attacker, with: pick)
                continue
            }
            let trades = candidates.filter { kills($0, attacker) && !strikesFirst(attacker, $0) && threat($0) <= threat(attacker) }
            if let pick = trades.min(by: { threat($0) < threat($1) }) {
                block(attacker, with: pick)
            }
        }
        // 1b. Dvojblok: dvě bytosti společně zabijí silného útočníka a ztratí méně, než on stojí (i proti menace).
        for attacker in attackers where battlefield.first(where: { $0.id == attacker.id })?.blockedBy.isEmpty ?? false {
            guard !attacker.has(.indestructible), !attacker.has(.firstStrike), !attacker.has(.doubleStrike) else { continue }
            let candidates = free(for: attacker)
            guard candidates.count >= 2 else { continue }
            var best: (Permanent, Permanent, Double)?
            for (index, first) in candidates.enumerated() {
                for second in candidates[(index + 1)...] {
                    let pair = [first, second]
                    let deadly = pair.contains { $0.has(.deathtouch) } || pair.reduce(0) { $0 + max(0, $1.power) } >= attacker.toughness - attacker.damage
                    guard deadly else { continue }
                    // Útočník rozdělí zranění tak, aby zabil co nejcennější blokaře (jako v `combatDamage`).
                    var left = attacker.has(.deathtouch) ? Int.max / 4 : attacker.power
                    var loss = 0.0
                    for blocker in pair.sorted(by: { threat($0) > threat($1) }) {
                        let need = attacker.has(.deathtouch) ? 1 : max(1, blocker.toughness - blocker.damage)
                        guard left >= need, !blocker.has(.indestructible) else { continue }
                        left -= need
                        loss += threat(blocker)
                    }
                    if threat(attacker) > loss + 0.5, best == nil || loss < best!.2 { best = (first, second, loss) }
                }
            }
            if let best {
                block(attacker, with: best.0)
                block(attacker, with: best.1)
            }
        }
        // 2. Přežít: dokud je útok smrtící (životy, jed nebo 21 od velitele), házet do cesty nejlevnější bytosti.
        var rounds = 0
        while rounds < 30 {
            rounds += 1
            let damage = unblockedDamage(to: seat)
            let infect = battlefield.filter { $0.attacking == seat && $0.blockedBy.isEmpty && $0.has(.infect) }.map(attackPower).reduce(0, +)
            let commander = commanderLethal(to: seat)
            guard damage >= players[seat].life || players[seat].poison + infect >= 10 || commander != nil else { break }
            let open = battlefield.filter { $0.attacking == seat && $0.blockedBy.isEmpty }
            let target = commander.flatMap { id in open.first { $0.id == id } } ?? open.max { attackPower($0) < attackPower($1) }
            guard let target else { break }
            let candidates = free(for: target).sorted { threat($0) < threat($1) }
            let needed = target.has(.menace) ? 2 : 1
            guard candidates.count >= needed else {
                // Tohohle zablokovat nejde; zkusit dalšího, jinak konec.
                let rest = open.filter { $0.id != target.id && free(for: $0).count >= ($0.has(.menace) ? 2 : 1) }
                guard let other = rest.max(by: { attackPower($0) < attackPower($1) }) else { break }
                for blocker in free(for: other).sorted(by: { threat($0) < threat($1) }).prefix(other.has(.menace) ? 2 : 1) {
                    block(other, with: blocker)
                }
                continue
            }
            for blocker in candidates.prefix(needed) { block(target, with: blocker) }
        }
        // Trénink pilota: bloky se zapíšou až po volbě (návrh AI, nebo oprava).
        guard pilot != nil else { return }
        let chosen = pilotBlocks(seat, attackers: attackers, ai: pairs)
        for index in battlefield.indices where battlefield[index].attacking == seat {
            battlefield[index].blockedBy = chosen.filter { $0.attacker == battlefield[index].id }.map(\.blocker)
            battlefield[index].blocked = !battlefield[index].blockedBy.isEmpty
        }
        for pair in chosen {
            guard let attacker = battlefield.first(where: { $0.id == pair.attacker }),
                  let blocker = battlefield.first(where: { $0.id == pair.blocker }) else { continue }
            note(seat, "blokuje \(cards[attacker.card].name) bytostí \(cards[blocker.card].name)")
        }
    }

    /// Pro testy: oba kroky bojového zranění nad ručně postaveným bojem.
    func testCombatDamage() {
        combatDamage(first: true)
        combatDamage(first: false)
    }

    private func combatDamage(first: Bool) {
        if fogged { return }
        struct Hit {
            var source: Int
            var creature: Int?
            var player: Int?
            var amount: Int
            /// Zranění planeswalkerovi, na kterého bytost útočí (CR 120.3c: ubírá věrnost).
            var planeswalker: Int?
        }
        /// Kam jde zranění nezablokovaného (nebo tramplujícího) útočníka: planeswalker, přebytek s trample jeho ovladateli (CR 702.19c).
        func unblockedHits(_ attacker: Permanent, _ defender: Int, _ amount: Int) -> [Hit] {
            guard let target = attacker.attackingPermanent else { return [Hit(source: attacker.id, player: defender, amount: amount)] }
            guard let walker = battlefield.first(where: { $0.id == target }) else { return [] }
            guard attacker.has(.trample) else { return [Hit(source: attacker.id, amount: amount, planeswalker: target)] }
            let absorbed = min(amount, max(0, walker.loyalty))
            var hits = absorbed > 0 ? [Hit(source: attacker.id, amount: absorbed, planeswalker: target)] : []
            if amount > absorbed { hits.append(Hit(source: attacker.id, player: defender, amount: amount - absorbed)) }
            return hits
        }
        func strikes(_ permanent: Permanent) -> Bool {
            let fast = permanent.has(.firstStrike) || permanent.has(.doubleStrike)
            return first ? fast : (!permanent.has(.firstStrike) || permanent.has(.doubleStrike))
        }
        var hits: [Hit] = []
        for attacker in battlefield {
            guard let defender = attacker.attacking else { continue }
            // Útočník řadí blokaře tak, aby zabil ty nejcennější.
            let blockers = damageOrder(attacker, attacker.blockedBy.compactMap { id in battlefield.first { $0.id == id } })
            if strikes(attacker) && attacker.power > 0 {
                if !attacker.blocked {
                    hits += unblockedHits(attacker, defender, attacker.power)
                } else {
                    var left = attacker.power
                    for (position, blocker) in blockers.enumerated() {
                        let lethal = remainingLethalDamage(on: blocker, from: attacker)
                        let last = position == blockers.count - 1 && !attacker.has(.trample)
                        let dealt = last ? left : min(left, lethal)
                        if dealt > 0 { hits.append(Hit(source: attacker.id, creature: blocker.id, amount: dealt)) }
                        left -= dealt
                    }
                    if attacker.has(.trample) && left > 0 {
                        hits += unblockedHits(attacker, defender, left)
                    }
                }
            }
            for blocker in blockers where strikes(blocker) && blocker.power > 0 {
                hits.append(Hit(source: blocker.id, creature: attacker.id, amount: blocker.power))
            }
        }
        var damagedPlayers: [(source: Permanent, player: Int)] = []
        for var hit in hits {
            guard let source = battlefield.first(where: { $0.id == hit.source }) else { continue }
            let from = DamageFrom(controller: source.controller, permanent: source, colors: colorsOf(source), combat: true)
            if let creature = hit.creature {
                // Ochrana před barvou zdroje: bojové zranění se předejde, lifelink nic nedá.
                if let target = battlefield.first(where: { $0.id == creature }), target.protection & colorsOf(source) != 0 { continue }
                hit.amount = dealDamage(creature, hit.amount, deathtouch: source.has(.deathtouch), from: from)
                if hit.amount == 0 { continue }
            } else if let target = hit.planeswalker, let index = index(of: target) {
                hit.amount = replacedDamage(hit.amount, from: from, to: .permanent(battlefield[index]))
                if hit.amount == 0 { continue }
                battlefield[index].loyalty -= hit.amount
                note(battlefield[index].controller, "\(cards[battlefield[index].card].name) dostává \(hit.amount) zranění od \(cards[source.card].name)")
            } else if let player = hit.player, players[player].alive {
                hit.amount = replacedDamage(hit.amount, from: from, to: .player(player))
                if hit.amount == 0 { continue }
                note(player, "dostává \(hit.amount) zranění od \(cards[source.card].name)\(source.has(.infect) ? " (jed)" : "")")
                players[player].damagedThisTurn += hit.amount
                if source.has(.infect) {
                    players[player].poison += hit.amount
                } else {
                    loseLife(player, hit.amount, cause: .combat)
                }
                players[player].poison += cards[source.card].toxic
                if let slot = source.commanderSlot {
                    players[player].commanderDamage[source.owner * 2 + slot] += hit.amount
                }
                if monarch == player { monarch = source.controller }
                damagedPlayers.append((source, player))
            }
            if source.has(.lifelink) { gainLife(source.controller, hit.amount) }
        }
        // „One or more … deal combat damage to a player“: jednou za každého zraněného hráče.
        var groupHits = Set<[Int]>()
        for entry in damagedPlayers where players[entry.source.controller].alive {
            let owner = entry.source.controller
            for permanent in battlefield where permanent.controller == owner {
                let model = cards[permanent.card]
                guard let effects = model.triggers[.groupCombatDamage], groupMatches(model.groupDamageFilter, entry.source),
                      groupHits.insert([permanent.id, entry.player]).inserted else { continue }
                push(effects, controller: owner, source: permanent.id)
            }
        }
        for entry in damagedPlayers where players[entry.source.controller].alive {
            let owner = entry.source.controller
            push(cards[entry.source.card].effects(.combatDamage), controller: owner, source: entry.source.id)
            for attached in battlefield where attached.attachedTo == entry.source.id && attached.controller == owner {
                push(cards[attached.card].effects(.hostCombatDamage), controller: owner, source: entry.source.id)
            }
            for permanent in battlefield where permanent.controller == owner {
                let model = cards[permanent.card]
                guard let effects = model.triggers[.teamCombatDamage], groupMatches(model.teamDamageFilter, entry.source),
                      !model.teamDamageCountersOnly || entry.source.counters > 0 else { continue }
                push(effects, controller: owner, source: permanent.id)
            }
            if isArmy(entry.source) { trigger(.armyCombatDamage, of: owner) }
            // Prsten úrovně 4: když nositel zraní hráče, každý soupeř ztratí 3 životy.
            if isRingBearer(entry.source, level: 4) { push([.loseLifeOpponents(.fixed(3))], controller: owner, source: entry.source.id) }
        }
        checkState()
        resolveStack()
    }
}
