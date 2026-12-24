import Foundation

// Provedení efektů: co každý `Effect` udělá se hrou.

extension EngineGame {
    // MARK: - Efekty

    func refreshGraveyardTypeScaling() {
        // Karta kouzla už je ve hřbitově, když se po vyhodnocení kontroluje smrtelné zranění.
        if battlefield.contains(where: {
            if case .graveyardTypes? = cards[$0.card].scaling?.count { return true }
            return false
        }) {
            refreshStatics()
        }
    }

    /// Kolik toho hráč má (pro sílu „podle počtu“).
    func count(_ what: Count, for seat: Int) -> Int {
        func mine(_ test: (Permanent) -> Bool) -> Int { battlefield.filter { $0.controller == seat && test($0) }.count }
        switch what {
        case .permanents, .opponentPermanents, .allPermanents, .greatestPower, .greatestToughness, .totalToughness, .totalPower, .devotion:
            return queueCount(what, for: seat)
        case .lands: return mine { $0.types.contains(.land) }
        case .landType(let type): return mine { $0.types.contains(.land) && cards[$0.card].subtypes.contains(type) }
        case .hand: return players[seat].hand.count
        case .creatures: return mine(\.isCreature)
        case .attackingCreatures: return mine { $0.isCreature && $0.attacking != nil }
        case .colorsAmongPermanents:
            let hues = battlefield.filter { $0.controller == seat }.reduce(ManaMask(0)) { $0 | cards[$1.card].colors }
            return (hues & ManaBit.anyColor).nonzeroBitCount
        case .landsAndLandCardsInGraveyard:
            return mine { $0.types.contains(.land) } + players[seat].graveyard.filter { cards[$0].isLand }.count
        case .party: return partySize(seat)
        case .artifacts: return mine { $0.types.contains(.artifact) }
        case .enchantments: return mine { $0.types.contains(.enchantment) }
        case .subtype(let type): return mine { $0.isCreature && cards[$0.card].subtypes.contains(type) }
        case .life: return max(0, players[seat].life)
        case .landCardsInGraveyard: return players[seat].graveyard.filter { cards[$0].isLand }.count
        case .auras: return mine { cards[$0.card].isAura }
        case .noncreatureArtifactValue:
            return battlefield.filter { $0.controller == seat && $0.types.contains(.artifact) && !$0.isCreature && !$0.isToken }
                .reduce(0) { $0 + cards[$1.card].manaValue }
        case .opponentGraveyards:
            return players.indices.filter { $0 != seat }.reduce(0) { $0 + players[$1].graveyard.count }
        case .graveyardTypes(let opponentsOnly):
            let seats = opponentsOnly ? opponents(of: seat) : players.indices.filter { players[$0].alive }
            var types = CardTypes()
            for other in seats {
                for card in players[other].graveyard { types.formUnion(cards[card].typesInGraveyard) }
            }
            return types.rawValue.nonzeroBitCount
        case .graveyard(let creaturesOnly, let spellsOnly, let all):
            let seats = all ? Array(players.indices) : [seat]
            return seats.flatMap { players[$0].graveyard }.filter { card in
                let model = cards[card]
                if creaturesOnly { return model.isCreature }
                if spellsOnly { return model.types.contains(.instant) || model.types.contains(.sorcery) }
                return true
            }.count
        }
    }

    func amountValue(_ amount: Amount, x: Int, controller: Int, source: Int? = nil) -> Int {
        switch amount {
        case .fixed(let value): value
        case .x: x
        case .perCreature: battlefield.filter { $0.controller == controller && $0.isCreature }.count
        case .halfX: x / 2
        case .count(let what): count(what, for: controller)
        case .sourcePower: source.flatMap { index(of: $0) }.map { max(0, battlefield[$0].power) } ?? 0
        case .opponents: players.indices.filter { $0 != controller && players[$0].alive }.count
        }
    }

    func matches(_ filter: PermFilter, _ permanent: Permanent) -> Bool {
        if permanent.emblem { return false }
        guard !filter.types.isDisjoint(with: permanent.types) else { return false }
        if filter.flyingOnly && !permanent.has(.flying) { return false }
        if filter.noFlying && permanent.has(.flying) { return false }
        if let minimum = filter.minPower, permanent.power < minimum { return false }
        if let maximum = filter.maxPower, permanent.power > maximum { return false }
        if let maximum = filter.maxValue, permanent.isToken ? false : cards[permanent.card].manaValue > maximum { return false }
        if filter.tappedOnly && !permanent.tapped && permanent.attacking == nil { return false }
        if filter.noCounters && permanent.counters != 0 { return false }
        if let parity = filter.manaValueParity, (permanent.isToken ? 0 : cards[permanent.card].manaValue) % 2 != parity { return false }
        let model = cards[permanent.card]
        if filter.colors != 0 && model.colors & filter.colors == 0 { return false }
        if model.colors & filter.excludedColors != 0 { return false }
        if filter.excludedSubtypes.contains(where: model.isType) { return false }
        if !filter.excludedTypes.isDisjoint(with: permanent.types) { return false }
        if filter.nonlegendary && model.legendary { return false }
        if filter.legendaryOnly && !model.legendary { return false }
        if filter.nontoken && permanent.isToken { return false }
        if filter.tokenOnly && !permanent.isToken { return false }
        if filter.nonbasic && model.basic { return false }
        let hues = (model.colors & ManaBit.anyColor).nonzeroBitCount
        if filter.multicolored && hues < 2 { return false }
        if filter.monocolored && hues != 1 { return false }
        return true
    }

    func apply(_ effects: [Effect], controller: Int, source: Int?, x: Int) {
        resolvingEffects += 1
        defer { resolvingEffects -= 1 }
        // Vnořený efekt vyřeš před zbytkem věty. Rekurzivní volání velkého switchu
        // při plánování tahu vyčerpávalo zásobník pracovního vlákna.
        var remaining = effects[...]
        var currentX = x
        var pending: [(ArraySlice<Effect>, Int)] = []
        var first = true
        while !finished && players[controller].alive {
            guard let effect = remaining.popFirst() else {
                guard let next = pending.popLast() else { break }
                (remaining, currentX) = next
                continue
            }
            if !first { refreshGraveyardTypeScaling() }
            first = false
            let inner: [Effect]
            let innerX: Int
            switch effect {
            case .ifActiveHasMore(let what, let effects):
                // CR 603.4: podmínka musí stále platit při vyhodnocení.
                guard active != controller, count(what, for: active) > count(what, for: controller) else { continue }
                inner = effects
                innerX = 0
            case .payThen(let cost, let effects):
                guard wantsToPay(cost, for: effects, seat: controller), pay(controller, cost) else { continue }
                inner = effects
                innerX = currentX
            case .dice(let sides, let rows):
                let result = Int.random(in: 1...max(1, sides), using: &random)
                note(controller, "hází k\(sides): \(result)")
                guard let row = rows.first(where: { $0.low <= result && result <= $0.high }) else { continue }
                inner = row.effects
                innerX = currentX
            default:
                apply(effect, controller: controller, source: source, x: currentX)
                continue
            }
            if !remaining.isEmpty { pending.append((remaining, currentX)) }
            remaining = inner[...]
            currentX = innerX
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func apply(_ effect: Effect, controller: Int, source: Int?, x: Int) {
        func value(_ amount: Amount) -> Int { amountValue(amount, x: x, controller: controller, source: source) }
        if aim != nil, applyAimed(effect, controller: controller, source: source, x: x) { return }
        switch effect {
        case .draw(let amount):
            draw(controller, value(amount))
        case .eachPlayerDraws(let amount):
            for seat in players.indices where players[seat].alive { draw(seat, value(amount)) }
        case .opponentDraws(let amount):
            // Cílový soupeř: ten, kdo je nejmenší hrozbou (jemu karty pomůžou nejmíň).
            if let seat = opponents(of: controller).min(by: { playerThreat($0) < playerThreat($1) }) { draw(seat, value(amount)) }
        case .discardSelf(let count):
            discard(controller, count)
        case .opponentsDiscard(let count):
            for seat in opponents(of: controller) { discard(seat, count) }
        case .loseLifeOpponents(let amount):
            for seat in opponents(of: controller) { loseLife(seat, value(amount), cause: .lifeLoss) }
        case .loseLifeTarget(let amount):
            if let seat = preferredOpponent(controller) { loseLife(seat, value(amount), cause: .lifeLoss) }
        case .gainLife(let amount):
            gainLife(controller, value(amount))
        case .loseLifeSelf(let count):
            loseLife(controller, count, cause: .lifeLoss)
        case .damage(let amount, let target):
            let damage = value(amount)
            let from = damageSource(controller: controller, source: source)
            switch target {
            case .player:
                if let seat = preferredOpponent(controller) { damagePlayer(seat, damage, from: from) }
            case .creature(let filter):
                if let id = bestKill(controller, filter: filter, damage: damage) { dealDamage(id, damage, from: from) }
            case .any:
                let walker = bestPlaneswalkerKill(controller, damage: damage)
                let creatureThreat = battlefield.filter { $0.controller != controller && $0.isCreature }
                    .filter { $0.toughness - $0.damage <= damage }.map(threat).max() ?? 0
                if let seat = opponents(of: controller).first(where: { players[$0].life <= damage }) {
                    damagePlayer(seat, damage, from: from)
                } else if let walker, walker.value >= creatureThreat {
                    payWard(controller, walker.id)
                    dealDamage(walker.id, damage, from: from)
                } else if let id = bestKill(controller, filter: .creature, damage: damage, minimumThreat: 2.5) {
                    dealDamage(id, damage, from: from)
                } else if let seat = preferredOpponent(controller) {
                    damagePlayer(seat, damage, from: from)
                }
            }
        case .damageOpponents(let amount):
            for seat in opponents(of: controller) { damagePlayer(seat, value(amount), from: damageSource(controller: controller, source: source)) }
        case .damageAllCreatures(let amount, let filter, let oneSided):
            let damage = value(amount)
            for permanent in battlefield where permanent.isCreature && matches(filter, permanent) {
                if oneSided && permanent.controller == controller { continue }
                dealDamage(permanent.id, damage, from: damageSource(controller: controller, source: source))
            }
        case .destroy(let filter, let exile, let count):
            for _ in 0..<count {
                guard let id = bestTarget(controller, filter: filter, destroy: !exile) else { break }
                if exile { remove(id, to: .exile) } else { destroy(id) }
            }
        case .flicker(let flicker):
            for pick in flickerTargets(controller, flicker, source: source) {
                guard let index = index(of: pick.id) else { continue }
                let permanent = battlefield[index]
                if permanent.controller != controller { payWard(controller, pick.id) }
                remove(pick.id, to: .exile)
                // Žeton v exilu zaniká, velitel jde do příkazové zóny (CR 111.7, 903.9a).
                guard !permanent.isToken, permanent.commanderSlot == nil else { continue }
                let card = permanent.printed ?? permanent.card
                let seat = flicker.yourControl ? controller : permanent.owner
                guard players[seat].alive else { continue }
                if flicker.delayed {
                    delayedReturns.append(DelayedReturn(card: card, seat: seat))
                } else {
                    let id = enter(card, controller: seat, owner: permanent.owner, tapped: flicker.tapped)
                    if flicker.counter, let back = self.index(of: id) { battlefield[back].counters += 1 }
                }
            }
        case .conditional(let condition, let effects):
            if allows(condition, seat: controller) { apply(effects, controller: controller, source: source, x: x) }
        case .hideaway(let count):
            hideaway(controller, count: count, source: source)
        case .playHidden:
            playHidden(controller, source: source)
        case .exileUntilLeaves(let filter):
            // Zdroj už není na bojišti: nic se nevyhostí (CR 610.3c).
            guard let source, index(of: source) != nil,
                  let id = bestTarget(controller, filter: filter, destroy: false), let target = index(of: id) else { break }
            let held = battlefield[target]
            remove(id, to: .exile)
            if !held.isToken, held.commanderSlot == nil, let index = index(of: source) {
                battlefield[index].holding.append(DelayedReturn(card: held.printed ?? held.card, seat: held.owner))
            }
        case .destroyAll(let filter, let exile, let oneSided):
            let victims = battlefield.filter { permanent in
                matches(filter, permanent) && !(oneSided && permanent.controller == controller)
                    && (exile || !permanent.has(.indestructible)) && permanent.id != source
            }.map(\.id)
            for id in victims { if exile { remove(id, to: .exile) } else { destroy(id) } }
        case .exileByParity:
            var filter = PermFilter(types: .creature)
            filter.manaValueParity = bestParity(controller).parity
            let victims = battlefield.filter { matches(filter, $0) && $0.id != source }.map(\.id)
            for id in victims { remove(id, to: .exile) }
        case .bounce(let filter):
            if let id = bestTarget(controller, filter: filter, destroy: false) { remove(id, to: .hand) }
        case .bounceAll(let filter, let oneSided):
            let victims = battlefield.filter { matches(filter, $0) && !(oneSided && $0.controller == controller) && $0.id != source }
            for id in victims.map(\.id) { remove(id, to: .hand) }
        case .weaken(let amount):
            let drop = value(amount)
            if let id = bestKill(controller, filter: .creature, damage: drop, toughnessOnly: true), let index = index(of: id) {
                battlefield[index].tempPower -= drop
                battlefield[index].tempToughness -= drop
            }
        case .weakenAll(let amount, let oneSided):
            let drop = value(amount)
            for index in battlefield.indices where battlefield[index].isCreature {
                if oneSided && battlefield[index].controller == controller { continue }
                battlefield[index].tempPower -= drop
                battlefield[index].tempToughness -= drop
            }
        case .bite(let fight):
            let mine = source.flatMap { id in battlefield.first { $0.id == id && $0.isCreature } }
                ?? battlefield.filter { $0.controller == controller && $0.isCreature }.max { $0.power < $1.power }
            guard let mine, mine.power > 0,
                  let id = bestKill(controller, filter: .creature, damage: mine.power, deathtouch: mine.has(.deathtouch)),
                  let target = battlefield.first(where: { $0.id == id })
            else { break }
            dealDamage(id, mine.power, deathtouch: mine.has(.deathtouch),
                       from: DamageFrom(controller: mine.controller, permanent: mine, colors: colorsOf(mine)))
            if fight {
                dealDamage(mine.id, target.power, deathtouch: target.has(.deathtouch),
                           from: DamageFrom(controller: target.controller, permanent: target, colors: colorsOf(target)))
            }
        case .edict(let count):
            for seat in opponents(of: controller) {
                for _ in 0..<count {
                    let creatures = battlefield.filter { $0.controller == seat && $0.isCreature }
                    guard let victim = creatures.min(by: { threat($0) < threat($1) }) else { break }
                    sacrifice(victim.id)
                }
            }
        case .steal(let filter):
            if let id = bestTarget(controller, filter: filter, destroy: false), let index = index(of: id) {
                battlefield[index].controller = controller
                battlefield[index].sick = true
                battlefield[index].tapped = false
                battlefield[index].attacking = nil
                refreshStatics()
            }
        case .tokens(let amount, let power, let toughness, let keywords, let subtype):
            // Strop na žetony: nekonečné smyčky spouštěčů nesmí zahltit stůl.
            let room = 60 - battlefield.filter { $0.controller == controller }.count
            let count = min(12, tokenCount(value(amount), controller: controller), room)
            guard count > 0 else { break }
            cards.append(.token(power: power, toughness: toughness, keywords: keywords, subtype: subtype))
            let model = cards.count - 1
            for _ in 0..<count { enter(model, controller: controller, token: true) }
            trigger(.tokensCreated, of: controller)
        case .sacrificeNewTokensAtEnd:
            let model = cards.count - 1
            for index in battlefield.indices where battlefield[index].card == model && battlefield[index].isToken {
                battlefield[index].sacrificeAtEndStep = true
            }
        case .treasure(let amount):
            var treasure = EngineCard.token(power: 0, toughness: 0, keywords: [], subtype: "Treasure")
            treasure.types = .artifact
            treasure.mana = [ManaBit.anyColor]
            cards.append(treasure)
            for _ in 0..<min(8, tokenCount(value(amount), controller: controller)) {
                let id = enter(cards.count - 1, controller: controller, token: true)
                if let index = index(of: id) { battlefield[index].sacForMana = true }
            }
        case .rampLand(let count, let tapped):
            for _ in 0..<count {
                guard let position = landInLibrary(controller) else { break }
                let card = players[controller].library.remove(at: position)
                enter(card, controller: controller, tapped: tapped)
            }
        case .landToHand(let count):
            for _ in 0..<count {
                guard let position = landInLibrary(controller) else { break }
                players[controller].hand.append(players[controller].library.remove(at: position))
            }
        case .landFromHand(let count):
            for _ in 0..<count {
                guard let position = players[controller].hand.firstIndex(where: { cards[$0].isLand }) else { break }
                enter(players[controller].hand.remove(at: position), controller: controller)
            }
        case .tutor(let types, let toBattlefield):
            guard let position = tutorChoice(controller, types: types, permanentOnly: toBattlefield) else { break }
            let card = players[controller].library.remove(at: position)
            note(controller, "hledá v knihovně \(cards[card].name)")
            if toBattlefield { enter(card, controller: controller) } else { players[controller].hand.append(card) }
        case .pump(let power, let toughness, let keywords):
            let ready = battlefield.filter { $0.controller == controller && $0.isCreature && $0.canAct && !$0.tapped }
            let pool = ready.isEmpty ? battlefield.filter { $0.controller == controller && $0.isCreature } : ready
            let focused = pumpFocus.flatMap { id in battlefield.first { $0.id == id && $0.controller == controller } }
            if let best = focused ?? pool.max(by: { $0.power < $1.power }), let index = index(of: best.id) {
                battlefield[index].tempPower += value(power)
                battlefield[index].tempToughness += value(toughness)
                battlefield[index].tempKeywords.formUnion(keywords)
            }
        case .pumpSelf(let power, let toughness, let keywords):
            if let source, let index = index(of: source), battlefield[index].isCreature {
                battlefield[index].tempPower += value(power)
                battlefield[index].tempToughness += value(toughness)
                battlefield[index].tempKeywords.formUnion(keywords)
            }
        case .tuckSelf:
            break
        case .payThen, .dice, .ifActiveHasMore:
            assertionFailure("Vnořené efekty zpracovává smyčka apply(_:controller:source:x:).")
        case .sacrificeSelf:
            if let source, index(of: source) != nil { sacrifice(source) }
        case .bounceSelf:
            if let source, index(of: source) != nil { remove(source, to: .hand) }
        case .regenerateSelf:
            if let source, let index = index(of: source) { battlefield[index].regenShields += 1 }
        case .pumpTeam(let power, let toughness, let keywords):
            for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature {
                battlefield[index].tempPower += value(power)
                battlefield[index].tempToughness += value(toughness)
                battlefield[index].tempKeywords.formUnion(keywords)
            }
        case .partyCombat(let target, let sourceColors):
            let colors = source.flatMap { index(of: $0) }.map { colorsOf(battlefield[$0]) } ?? sourceColors
            resolvePartyCombat(controller, target: target, colors: colors)
        case .counters(let amount, let target):
            let count = value(amount)
            switch target {
            case .own:
                if let source, let index = index(of: source), battlefield[index].isCreature { addCounters(index, count) }
            case .target:
                let creatures = battlefield.filter { $0.controller == controller && $0.isCreature }
                if let best = creatures.max(by: { threat($0) < threat($1) }), let index = index(of: best.id) {
                    addCounters(index, count)
                }
            case .team:
                for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature {
                    addCounters(index, count)
                }
            case .tribe(let subtype):
                for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature
                    && cards[battlefield[index].card].isType(subtype) {
                    addCounters(index, count)
                }
            }
        case .copyToken(let count, let own, let nonland):
            copyToken(controller, count: count, own: own, nonland: nonland)
        case .raise(let types, let toBattlefield, let anyGraveyard, let filter):
            let seats = anyGraveyard && toBattlefield ? players.indices.filter { players[$0].alive } : [controller]
            guard let pick = graveyardChoice(seats, types: types, permanentOnly: toBattlefield, filter: filter) else { break }
            let card = players[pick.seat].graveyard.remove(at: pick.index)
            if toBattlefield {
                enter(card, controller: controller, owner: pick.seat)
            } else {
                players[controller].hand.append(card)
            }
        case .proliferate:
            for index in battlefield.indices where battlefield[index].controller == controller {
                if battlefield[index].counters > 0 { addCounters(index, 1) }
                for name in battlefield[index].named.keys where battlefield[index].named[name]! > 0 { battlefield[index].named[name]! += 1 }
                if battlefield[index].types.contains(.planeswalker) { battlefield[index].loyalty += 1 }
                refreshBand(index)
            }
            for seat in opponents(of: controller) where players[seat].poison > 0 { players[seat].poison += 1 }
            refreshStatics()
        case .livingDeath:
            let seats = players.indices.filter { players[$0].alive }
            var returning: [Int: [Int]] = [:]
            for seat in seats {
                returning[seat] = players[seat].graveyard.filter { cards[$0].isCreature }
                players[seat].graveyard.removeAll { cards[$0].isCreature }
            }
            for permanent in battlefield where permanent.isCreature { remove(permanent.id, to: .graveyard) }
            for seat in seats where players[seat].alive {
                for card in returning[seat] ?? [] { enter(card, controller: seat) }
            }
        case .massReanimate:
            let creatures = players[controller].graveyard.filter { cards[$0].isCreature }
            players[controller].graveyard.removeAll { cards[$0].isCreature }
            for card in creatures { enter(card, controller: controller) }
        case .mill(let amount):
            for seat in opponents(of: controller) {
                for _ in 0..<min(value(amount), players[seat].library.count) {
                    if let card = players[seat].library.popLast() {
                        players[seat].graveyard.append(card)
                        players[seat].milledThisTurn.append(card)
                    }
                }
            }
        case .artifactToken(let amount, let kind):
            var token = EngineCard.token(power: 0, toughness: 0, keywords: [], subtype: kind.rawValue.capitalized)
            token.types = .artifact
            token.activated = [kind.ability]
            cards.append(token)
            for _ in 0..<min(8, tokenCount(value(amount), controller: controller)) {
                enter(cards.count - 1, controller: controller, token: true)
            }
        case .millSelf(let amount):
            mill(controller, value(amount))
        case .millEach(let amount):
            for seat in players.indices where players[seat].alive { mill(seat, value(amount)) }
        case .scry(let count):
            scry(controller, count, surveil: false)
        case .surveil(let count):
            scry(controller, count, surveil: true)
        case .exileGraveyards(let all):
            // Jeden cíl: soupeř s nejvíc kartami na hřbitově.
            let seats = all ? Array(players.indices) : opponents(of: controller).max { players[$0].graveyard.count < players[$1].graveyard.count }.map { [$0] } ?? []
            for seat in seats {
                players[seat].graveyard.removeAll()
            }
        case .extraTurn:
            players[controller].extraTurns += 1
        case .monarch:
            monarch = controller
        case .amass(let amount, let subtype):
            amass(controller, value(amount), subtype: subtype)
        case .ringTempts:
            temptRing(controller)
        case .loseThirdOfLife:
            for seat in players.indices where players[seat].alive {
                loseLife(seat, (max(0, players[seat].life) + 2) / 3, cause: .lifeLoss)
            }
        case .pumpTribe(let subtype, let power, let toughness):
            for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature
                && cards[battlefield[index].card].isType(subtype) {
                battlefield[index].tempPower += power
                battlefield[index].tempToughness += toughness
            }
        case .populate:
            populate(controller)
        case .graveToTop(let types):
            if let pick = graveyardChoice([controller], types: types, permanentOnly: false) {
                let card = players[controller].graveyard.remove(at: pick.index)
                players[controller].library.append(card)
            }
        case .fetchBasic, .edictLostLifeGreatestPower, .menaceToAttackersOfOpponents, .doubleStrikeDistinctPowers, .minusCounterNonColor, .bounceLandOrSacrifice:
            applyQueue(effect, controller: controller, source: source)
        case .untapCountered, .raiseTribe, .revealUntilLand, .manaFromCounters, .winGame, .opponentsDrawYouMatch, .raiseMilled, .setBase:
            applyQueue(effect, controller: controller, source: source)
        case .tapLock(let count):
            tapDown(controller, count: count, stun: false, lock: source)
        case .addMana(let amount):
            players[controller].floating += Array(repeating: ManaBit.anyColor, count: min(10, value(amount)))
        case .tapDown(let count, let stun):
            tapDown(controller, count: count, stun: stun)
        case .animate(let power, let toughness, let keywords):
            if let source { animate(source, power: power, toughness: toughness, keywords: keywords) }
        case .cantBlock:
            applyCantBlock(controller)
        case .threaten(let filter, let power, let keywords, let sacrifice):
            threaten(controller, filter: filter, power: power, keywords: keywords, sacrifice: sacrifice)
        case .fog:
            fogged = true
        case .shieldYou:
            players[controller].damageShield = true
        case .protectionFromColor(let creatures):
            grantProtection(controller, creatures: creatures)
        case .tapHost:
            tapHost(source)
        case .attachSelf(let subtype, let legendary, let keywords):
            attachSelf(source, seat: controller, subtype: subtype, legendary: legendary, keywords: keywords)
        case .copySelf:
            copySelf(source, seat: controller)
        case .digOnto(let dig):
            digOnto(controller, dig)
        case .bolster(let count):
            bolster(controller, count: count)
        case .support(let count):
            support(controller, count: count, source: source)
        case .returnLand:
            returnLand(controller, source: source)
        case .dayNight(let toNight):
            // Vlkodlak (CR 701.27): noc po tahu bez kouzel, den po tahu, kdy jeden hráč seslal dvě a víc.
            let casts = players.map(\.castLastTurn)
            let flip = toNight ? casts.allSatisfy { $0 == 0 } : casts.contains { $0 >= 2 }
            if flip, let source, let index = index(of: source) { transform(index) }
        case .untapSelf:
            if let source, let index = index(of: source) { battlefield[index].tapped = false }
        case .untapTarget(let types, let another):
            untapTarget(types, another: another, controller: controller, source: source)
        case .graveyardHate(let count, let bottom):
            graveyardHate(count, bottom: bottom, controller: controller)
        case .holdUntilNextTurn(let hold):
            applyHold(hold, controller: controller)
        case .addColoredMana(let masks):
            players[controller].floating += masks
        case .goad(let count):
            let targets = battlefield.filter { $0.controller != controller && $0.isCreature && !$0.has(.hexproof) && !$0.has(.shroud) }
                .sorted { $0.power > $1.power }.prefix(count)
            for target in targets {
                if let index = index(of: target.id) { battlefield[index].goadedBy = controller }
            }
            if !targets.isEmpty { note(controller, "provokuje (goad) " + targets.map { cards[$0.card].name }.joined(separator: ", ")) }
        case .newHand(let amount, let optional):
            let count = value(amount)
            guard !optional || wantsNewHand(controller, draw: count) else { break }
            note(controller, "odhazuje celou ruku (\(players[controller].hand.count) karet) a lízne \(count)")
            players[controller].graveyard += players[controller].hand
            players[controller].hand.removeAll()
            draw(controller, count)
        case .copySpell(let count, let own):
            copySpell(controller, count: count, own: own)
        case .vote(let vote):
            resolveVote(controller, vote)
        case .energy(let amount):
            players[controller].energy += max(0, value(amount))
        case .namedCounters(let name, let amount, let onTarget):
            let count = max(0, value(amount))
            let target = onTarget
                ? battlefield.filter { $0.controller == controller && $0.isCreature }.max { threat($0) < threat($1) }?.id
                : source
            if count > 0, let target, let index = index(of: target) {
                battlefield[index].named[name, default: 0] += count
                refreshStatics()
            }
        case .voteExile:
            voteExile(controller)
        case .monstrosity(let amount):
            // CR 701.37a: jen když zdroj ještě není monstrózní; X ve spouštěči je N (CR 701.37c).
            guard let source, let index = index(of: source), !battlefield[index].monstrous else { break }
            let count = max(0, value(amount))
            let model = cards[battlefield[index].card]
            if battlefield[index].isCreature { addCounters(index, count) }
            battlefield[index].monstrous = true
            battlefield[index].baseKeywords.formUnion(model.monstrousKeywords)
            note(controller, "\(model.name) je monstrózní (+\(count))")
            push(model.effects(.becomesMonstrous), controller: controller, source: source, x: count)
            refreshStatics()
        case .emblem(let text, let opponents):
            guard let model = EngineCard.emblem(text) else { break }
            for seat in opponents ? self.opponents(of: controller) : [controller] where players[seat].alive {
                cards.append(model)
                let id = enter(cards.count - 1, controller: seat)
                if let index = index(of: id) {
                    battlefield[index].emblem = true
                    battlefield[index].sick = false
                }
                note(seat, "dostává emblém")
            }
            refreshStatics()
        case .explore(let onTarget):
            explore(controller, creature: onTarget ? bestOwnCreature(controller) : source)
        case .connive(let amount, let onTarget):
            connive(controller, count: max(1, value(amount)), creature: onTarget ? bestOwnCreature(controller) : source)
        case .discover(let limit):
            discover(controller, limit: limit)
        case .prepare:
            // CR 723.3a: jen permanent s prepare kouzlem a jen když ještě připravený není.
            guard let source, let index = index(of: source), !battlefield[index].prepared,
                  cards[battlefield[index].printed ?? battlefield[index].card].layout == "prepare",
                  cards[battlefield[index].printed ?? battlefield[index].card].back != nil else { break }
            battlefield[index].prepared = true
            note(controller, "\(cards[battlefield[index].card].name) je připravený")
        case .transform:
            guard let source, let index = index(of: source) else { break }
            transform(index)
        case .levelUp:
            guard let source, let index = index(of: source) else { break }
            battlefield[index].named["level", default: 0] += 1
            refreshBand(index)
            refreshStatics()
        case .adapt(let amount):
            // CR 701.46a: jen když na zdroji nejsou žetony +1/+1.
            guard let source, let index = index(of: source), battlefield[index].counters == 0 else { break }
            addCounters(index, max(0, value(amount)))
            refreshStatics()
        case .manifest(let amount, let dread, let cloak):
            for _ in 0..<min(value(amount), 10) { manifest(controller, dread: dread, cloak: cloak) }
        case .impulse(let amount, let window, let spellsOnly, let free):
            impulse(controller, count: value(amount), window: window, spellsOnly: spellsOnly, free: free)
        case .wheel(let count):
            note(controller, "každý hráč odhazuje ruku a lízne \(count)")
            for seat in players.indices where players[seat].alive {
                players[seat].graveyard += players[seat].hand
                players[seat].hand.removeAll()
                draw(seat, count)
            }
        }
    }
}
