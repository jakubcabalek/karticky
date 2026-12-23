import Foundation

// „Najdi výhru“: co jde v dané chvíli zahrát (země, kouzla, schopnosti, vybavení) a na jaké cíle.
// Engine si při simulaci her cíle vybírá sám; tady je volí hledání a předá je přes `EngineGame.aims`.

/// Cíl jednoho efektu kouzla nebo schopnosti.
struct EffectAim: Hashable, Sendable {
    /// `nil` = hostitel aury.
    var effect: Effect?
    var player: Int?
    var permanents: [Int] = []
}

extension EngineGame {
    var isCombat: Bool { battlefield.contains { $0.attacking != nil } }

    /// Hostitel aury zvolený hledáním.
    func aimedHost() -> Int? {
        aim?.first { $0.effect == nil }?.permanents.first.flatMap { id in index(of: id) != nil ? id : nil }
    }

    /// Provede efekt na předem zvolený cíl. `false` = efekt cíl nemá, provede ho engine běžně.
    func applyAimed(_ effect: Effect, controller: Int, source: Int?, x: Int) -> Bool {
        guard let position = aim?.firstIndex(where: { $0.effect == effect }), let chosen = aim?.remove(at: position) else { return false }
        func value(_ amount: Amount) -> Int { amountValue(amount, x: x, controller: controller, source: source) }
        // Cíl, na který už mířit nejde, efekt mine (CR 608.2b).
        let targets = chosen.permanents.filter { id in
            guard let permanent = battlefield.first(where: { $0.id == id }) else { return false }
            if permanent.controller == controller { return !permanent.has(.shroud) && permanent.protection & resolvingColors == 0 }
            guard targetable(permanent, by: controller) else { return false }
            payWard(controller, id)
            return true
        }
        switch effect {
        case .damage(let amount, _):
            let from = damageSource(controller: controller, source: source)
            if let player = chosen.player { damagePlayer(player, value(amount), from: from) }
            for id in targets { dealDamage(id, value(amount), from: from) }
        case .loseLifeTarget(let amount):
            if let player = chosen.player { loseLife(player, value(amount), cause: .lifeLoss) }
        case .destroy(_, let exile, _):
            for id in targets { if exile { remove(id, to: .exile) } else if !isIndestructible(id) { destroy(id) } }
        case .bounce:
            for id in targets { remove(id, to: .hand) }
        case .weaken(let amount):
            let drop = value(amount)
            boost(targets, power: -drop, toughness: -drop, keywords: [])
        case .pump(let power, let toughness, let keywords):
            boost(targets, power: value(power), toughness: value(toughness), keywords: keywords)
        case .counters(let amount, .target):
            for id in targets { if let index = index(of: id) { addCounters(index, value(amount)) } }
        case .tapDown:
            for id in targets { if let index = index(of: id) { battlefield[index].tapped = true } }
        case .cantBlock:
            for id in targets { if let index = index(of: id) { battlefield[index].cantBlock = true } }
        case .threaten(_, let power, let keywords, let sacrifice):
            for id in targets { borrow(id, seat: controller, power: power, keywords: keywords, sacrifice: sacrifice) }
        default:
            assertionFailure("Efekt s cílem, který hledání výhry neumí provést.")
        }
        return true
    }

    private func isIndestructible(_ id: Int) -> Bool { battlefield.first { $0.id == id }?.has(.indestructible) ?? false }

    private func boost(_ ids: [Int], power: Int, toughness: Int, keywords: Abilities) {
        for id in ids {
            guard let index = index(of: id), battlefield[index].isCreature else { continue }
            battlefield[index].tempPower += power
            battlefield[index].tempToughness += toughness
            battlefield[index].tempKeywords.formUnion(keywords)
        }
    }
}

extension WinFinder {
    /// Všechno, co jde teď zahrát, i s vyhodnocením.
    func plays(_ game: EngineGame, stage: Stage) -> [Branch] {
        let reactive = hasCastPayoff(game)
        var result: [Branch] = []
        var tried = Set<String>()
        for (handIndex, card) in game.players[seat].hand.enumerated() {
            // Líznuté neznámé karty nemají `readings`, zahrát nejdou.
            guard let reading = readings[card], reading.certain || allowsUncertain else { continue }
            let model = game.cards[card]
            guard tried.insert(model.name).inserted else { continue }
            if model.isLand {
                if stage != .combat { result += playLand(game, handIndex: handIndex, card: card) }
            } else if model.counter == nil, !model.noManaCost, stage != .combat || model.instantSpeed,
                      useful(model, stage: stage, reactive: reactive, in: game) {
                result += casts(game, handIndex: handIndex, card: card, reading: reading, stage: stage)
            }
        }
        for permanent in game.battlefield where permanent.controller == seat && !permanent.abilitiesLost {
            result += abilities(game, permanent, stage: stage)
        }
        return result
    }

    // MARK: - Země a kouzla

    private func playLand(_ game: EngineGame, handIndex: Int, card: Int) -> [Branch] {
        let extra = game.battlefield.filter { $0.controller == seat }.reduce(0) { $0 + game.cards[$1.card].extraLands }
        guard game.players[seat].landsPlayed < 1 + extra else { return [] }
        let next = copy(game)
        next.players[seat].hand.remove(at: handIndex)
        next.players[seat].landsPlayed += 1
        next.enter(card, controller: seat)
        return finished(next, WinStep(kind: .land, text: "Zahraj zemi \(title(card, in: game))."))
    }

    private func casts(_ game: EngineGame, handIndex: Int, card: Int, reading: WinReading, stage: Stage) -> [Branch] {
        let model = game.cards[card]
        guard model.castExtra.isEmpty || game.extraPenalty(model.castExtra, seat: seat, source: nil, inHand: true) != nil else { return [] }
        let cost = game.spellCost(seat, card, fromHand: true)
        guard game.canPay(seat, cost) else { return [] }
        let spare = game.availableMana(seat).count - cost.total
        if cost.hasX && spare < 1 { return [] }
        var result: [Branch] = []
        for mode in model.modes.isEmpty ? [0] : Array(model.modes.indices) {
            let base = model.modes.indices.contains(mode) ? model.modes[mode] : []
            for kicked in model.kicker == nil ? [false] : [false, true] {
                let effects = base + (kicked ? model.kickedEffects : [])
                if effects.contains(where: Self.unpredictable) { continue }
                let x = cost.hasX ? spare : 0
                game.resolvingColors = model.colors
                var options = aims(effects, in: game, source: nil, stage: stage, x: x, reading: reading)
                if model.isAura { options = hosts(model, in: game).map { [EffectAim(effect: nil, permanents: [$0])] } }
                game.resolvingColors = 0
                for option in options ?? [] {
                    let next = copy(game)
                    guard next.putOnStack(seat, card: card, handIndex: handIndex, commanderSlot: nil, x: x, mode: mode, kicked: kicked),
                          let item = next.stack.last(where: { $0.card == card }) else { continue }
                    next.aims?[item.uid] = option
                    var text = "Zahraj \(title(card, in: game))"
                    if x > 0 { text += " za X = \(x)" }
                    if kicked { text += " s kickerem" }
                    text += describe(option, in: game)
                    if model.modes.count > 1 {
                        text += reading.options.count == model.modes.count ? " („\(reading.options[mode])“)" : ", \(mode + 1). možnost"
                    }
                    let step = WinStep(kind: .cast, text: text + ".")
                    result += finished(next, step)
                }
            }
        }
        return result
    }

    private func hosts(_ aura: EngineCard, in game: EngineGame) -> [Int] {
        game.battlefield.filter { permanent in
            guard permanent.isCreature, (permanent.controller == seat) != (aura.attach?.hostile ?? false) else { return false }
            return permanent.controller == seat ? !permanent.has(.shroud) && permanent.protection & aura.colors == 0
                : game.targetable(permanent, by: seat)
        }.map(\.id)
    }

    /// Vyhodnotí zásobník a k prvnímu kroku připíše, co se při placení obětovalo.
    private func finished(_ game: EngineGame, _ step: WinStep) -> [Branch] {
        settle(game).filter { $0.game.players[seat].alive }.map { ([step] + $0.steps, $0.game) }
    }

    // MARK: - Schopnosti

    private func abilities(_ game: EngineGame, _ permanent: Permanent, stage: Stage) -> [Branch] {
        let model = game.cards[permanent.card]
        let reading = readings[permanent.card]
        // Vybavení jen v hlavní fázi (CR 702.6a).
        if let equip = model.attach?.equip { return stage == .main ? self.equip(game, permanent, cost: equip) : [] }
        var result: [Branch] = []
        if stage == .combat, let cost = model.firebreathing, permanent.attacking != nil {
            let next = copy(game)
            var count = 0
            while count < 30, next.pay(seat, cost), let index = next.index(of: permanent.id) {
                next.battlefield[index].tempPower += 1
                count += 1
            }
            if count > 0 { result.append(([WinStep(kind: .ability, text: "Aktivuj \(name(permanent, in: game)) \(count)× (+\(count)/+0).")], next)) }
        }
        for ability in model.activated {
            guard usable(ability, permanent, reading: reading, stage: stage, in: game) else { continue }
            let animates = ability.effects.contains { if case .animate = $0 { true } else { false } }
            if animates && (stage != .main || permanent.isCreature) { continue }
            let excluded = ability.tap || animates ? permanent.id : nil
            let x = ability.cost.hasX ? game.availableMana(seat, excluding: excluded).count - ability.cost.total : 0
            guard !ability.cost.hasX || x > 0, game.canPay(seat, ability.cost, extra: x, excluding: excluded) else { continue }
            game.resolvingColors = model.colors
            let options = aims(ability.effects, in: game, source: permanent.id, stage: stage, x: x, reading: reading)
            game.resolvingColors = 0
            for option in options ?? [] {
                let next = copy(game)
                guard next.pay(seat, ability.cost, extra: x, excluding: excluded), let index = next.index(of: permanent.id) else { continue }
                if let loyalty = ability.loyalty { next.battlefield[index].loyalty += loyalty }
                if ability.loyalty != nil || reading?.oncePerTurn == true { next.battlefield[index].usedAbility = true }
                if ability.tap { next.battlefield[index].tapped = true }
                next.payExtra(ability.extra, seat: seat, source: permanent.id)
                if ability.tap { next.watch(.becomesTapped, permanent) }
                let leaves = ability.sacrifice || ability.extra.contains(.exileSelf)
                if ability.sacrifice { next.sacrifice(permanent.id) } else if leaves { next.remove(permanent.id, to: .exile) }
                next.push(ability.effects, controller: seat, source: leaves ? nil : permanent.id, x: x)
                if let item = next.stack.last { next.aims?[item.uid] = option }
                let amount = x > 0 ? " za X = \(x)" : ""
                let text = "Aktivuj \(name(permanent, in: game))\(amount)\(describe(option, in: game))\(paid(from: game, to: next, except: permanent.id))."
                result += finished(next, WinStep(kind: .ability, text: text))
            }
        }
        return result
    }

    private func usable(_ ability: Activated, _ permanent: Permanent, reading: WinReading?, stage: Stage, in game: EngineGame) -> Bool {
        if permanent.usedAbility || ability.effects.isEmpty || ability.effects.contains(where: Self.unpredictable) { return false }
        if stage == .combat && (ability.loyalty != nil || reading?.sorceryAbilities == true) { return false }
        // Věrnost se na stůl nezadává: planeswalker smí jen schopnosti, které ji neubírají.
        if let loyalty = ability.loyalty, loyalty < 0 { return false }
        if ability.tap && (permanent.tapped || (permanent.isCreature && !permanent.canAct)) { return false }
        if let limit = ability.limit, !game.allows(limit, seat: seat) { return false }
        guard game.extraPenalty(ability.extra, seat: seat, source: permanent) != nil else { return false }
        return stage == .finish ? ability.effects.contains(where: reaches) : ability.effects.contains(where: helps)
    }

    /// Co padlo na zaplacení schopnosti („, obětuj Goblin“).
    private func paid(from before: EngineGame, to after: EngineGame, except source: Int) -> String {
        let alive = Set(after.battlefield.map(\.id))
        let gone = before.battlefield.filter { $0.controller == seat && $0.id != source && !alive.contains($0.id) && !$0.sacForMana }
        return gone.isEmpty ? "" : ", obětuj \(joined(gone.map { name($0, in: before) }))"
    }

    private func equip(_ game: EngineGame, _ equipment: Permanent, cost: EngineCost) -> [Branch] {
        guard game.canPay(seat, cost) else { return [] }
        return game.battlefield.filter { creature in
            creature.controller == seat && creature.isCreature && creature.id != equipment.attachedTo && !creature.has(.shroud) && !creature.tapped
        }.compactMap { creature in
            let next = copy(game)
            guard next.pay(seat, cost), let index = next.index(of: equipment.id) else { return nil }
            next.battlefield[index].attachedTo = creature.id
            next.refreshStatics()
            next.checkState()
            let text = "Vybav \(name(equipment, in: game)), cíl \(name(creature, in: game))."
            return ([WinStep(kind: .ability, text: text)], next)
        }
    }

    // MARK: - Co má smysl

    /// Něco na stole se spouští sesíláním nebo příchodem bytostí: smysl pak může mít jakákoli karta.
    private func hasCastPayoff(_ game: EngineGame) -> Bool {
        game.battlefield.contains { permanent in
            guard permanent.controller == seat else { return false }
            let model = game.cards[permanent.card]
            return permanent.has(.prowess) || model.triggers[.cast] != nil || model.triggers[.creatureEnters] != nil
                || model.triggers[.artifactEnters] != nil || !model.castWatches.isEmpty || !model.watches.isEmpty
        } || game.players[seat].hand.contains { game.cards[$0].storm }
    }

    private func useful(_ model: EngineCard, stage: Stage, reactive: Bool, in game: EngineGame) -> Bool {
        if reactive && stage != .combat { return true }
        if model.isPermanent {
            let effects = model.triggers.values.flatMap { $0 } + model.kickedEnters
            switch stage {
            case .main:
                return !model.isCreature || model.keywords.contains(.haste) || !effects.isEmpty || model.hasStatics || !model.anthems.isEmpty
                    || !model.activated.isEmpty || !model.combatRules.isEmpty || !model.damageReplacements.isEmpty || !model.costReductions.isEmpty
            case .combat: return !effects.isEmpty || model.hasStatics
            case .finish: return effects.contains(where: reaches) || !model.damageReplacements.isEmpty || !model.mana.isEmpty
            }
        }
        let effects = model.modes.flatMap { $0 } + model.kickedEffects
        switch stage {
        case .finish: return effects.contains(where: reaches)
        case .combat: return reactive || effects.contains(where: helps)
        case .main:
            // Pumpa instantem se vyplatí až po blocích, pokud nedává únik nebo haste; čisté zranění hráči až nakonec.
            if model.isInstant, effects.allSatisfy({ effect in
                if case .pump(_, _, let keywords) = effect { return keywords.isDisjoint(with: Self.evasion) }
                if case .pumpTeam(_, _, let keywords) = effect { return keywords.isDisjoint(with: Self.evasion) }
                return false
            }) { return false }
            return effects.contains(where: helps)
        }
    }

    private static let evasion: Abilities = [
        .flying, .menace, .unblockable, .haste, .fear, .intimidate, .skulk, .shadow, .horsemanship, .smallCantBlock,
    ]

    /// Efekt může hráče dorazit bez boje, nebo k tomu dá manu.
    private func reaches(_ effect: Effect) -> Bool {
        switch effect {
        case .damage(_, .any), .damage(_, .player), .damageOpponents, .loseLifeOpponents, .loseLifeTarget, .loseThirdOfLife, .winGame,
             .proliferate, .addMana, .addColoredMana, .treasure, .untapSelf, .untapTarget: true
        case .conditional(_, let inner), .payThen(_, let inner): inner.contains(where: reaches)
        default: false
        }
    }

    /// Efekt může pomoct k výhře v tomhle tahu (líznutí, životy ani mlýn ne).
    private func helps(_ effect: Effect) -> Bool {
        switch effect {
        case .draw, .eachPlayerDraws, .opponentDraws, .discardSelf, .opponentsDiscard, .gainLife, .loseLifeSelf, .scry, .surveil, .mill, .millSelf,
             .millEach, .graveyardHate, .exileGraveyards, .extraTurn, .fog, .shieldYou, .regenerateSelf, .sacrificeSelf, .goad, .impulse: false
        default: true
        }
    }

    // MARK: - Cíle

    /// Kombinace cílů pro efekty; `[[]]` = nic se necílí, `nil` = cíl chybí a zahrát to nejde.
    func aims(
        _ effects: [Effect], in game: EngineGame, source: Int?, stage: Stage, x: Int = 0, reading: WinReading? = nil
    ) -> [[EffectAim]]? {
        var combinations: [[EffectAim]] = [[]]
        for effect in effects {
            guard let options = targets(effect, in: game, source: source, stage: stage, x: x, reading: reading) else { continue }
            if options.isEmpty { return nil }
            // Dva stejné efekty („return two target creatures“) nemíří na totéž.
            combinations = combinations.flatMap { combination in
                options.filter { option in
                    !combination.contains { $0.effect == option.effect && !$0.permanents.isEmpty && $0.permanents == option.permanents }
                }.map { combination + [$0] }
            }
            if combinations.count > 60 {
                truncated = true
                combinations = Array(combinations.prefix(60))
            }
        }
        return combinations.isEmpty ? nil : combinations
    }

    /// Cíle jednoho efektu, `nil` = efekt necílí (nebo cíl zvolí engine).
    private func targets(
        _ effect: Effect, in game: EngineGame, source: Int?, stage: Stage, x: Int, reading: WinReading?
    ) -> [EffectAim]? {
        func players() -> [EffectAim] { goal.filter { game.players[$0].alive }.map { EffectAim(effect: effect, player: $0) } }
        func one(_ permanents: [Permanent]) -> [EffectAim] {
            var seen = Set<String>()
            return permanents.filter { seen.insert(appearance($0, in: game)).inserted }.map { EffectAim(effect: effect, permanents: [$0.id]) }
        }
        func rivals(_ filter: PermFilter) -> [Permanent] {
            game.battlefield.filter { permanent in
                guard permanent.controller != seat, game.matches(filter, permanent), game.targetable(permanent, by: seat) else { return false }
                if reading?.attackingOnly == true { return false }
                if reading?.blockingOnly == true, !game.battlefield.contains(where: { $0.blockedBy.contains(permanent.id) }) { return false }
                return true
            }.sorted { !$0.tapped && $1.tapped }
        }
        /// Po blocích má smysl jen blokař útočníka s trample (ostatní zůstanou zablokovaní, CR 509.1h).
        func removable(_ filter: PermFilter) -> [Permanent] {
            let pool = rivals(filter)
            guard stage == .combat, game.battlefield.contains(where: \.blocked) || game.scriptedBlocks != nil else { return pool }
            return pool.filter { target in
                !target.isCreature || game.battlefield.contains { $0.has(.trample) && $0.blockedBy.contains(target.id) }
            }
        }
        func own() -> [Permanent] {
            let mine = game.battlefield.filter {
                $0.controller == seat && $0.isCreature && !$0.has(.shroud) && $0.protection & game.resolvingColors == 0
            }
            if stage == .combat || reading?.attackingOnly == true { return mine.filter { $0.attacking != nil } }
            return reading?.blockingOnly == true ? [] : mine
        }
        switch effect {
        case .damage(let amount, .any):
            // Bytost má smysl jen, když ji zranění zabije.
            let damage = game.amountValue(amount, x: x, controller: seat, source: source)
            if damage <= 0 { return nil }
            let killable = removable(.creature).filter { damage >= $0.toughness - $0.damage }
            return players() + (stage == .finish ? [] : one(killable))
        case .damage(_, .player), .loseLifeTarget: return players()
        case .damage(_, .creature(let filter)): return one(removable(filter))
        case .destroy(let filter, _, let count): return several(removable(filter), count: count, effect: effect, in: game)
        case .bounce(let filter): return one(removable(filter))
        case .weaken: return one(removable(.creature))
        case .pump, .counters(_, .target): return one(own())
        case .tapDown(let count, _):
            return several(rivals(.creature).filter { !$0.tapped }, count: count, effect: effect, in: game)
        case .cantBlock: return one(rivals(.creature).filter { !$0.tapped && !$0.cantBlock })
        case .threaten(let filter, _, _, _): return one(rivals(filter))
        default: return nil
        }
    }

    /// Až `count` cílů najednou; „všechny“ (velký počet) je jediná možnost.
    private func several(_ pool: [Permanent], count: Int, effect: Effect, in game: EngineGame) -> [EffectAim] {
        if pool.isEmpty { return [] }
        if pool.count <= count { return [EffectAim(effect: effect, permanents: pool.map(\.id))] }
        var picks: [[Permanent]] = [[]]
        for _ in 0..<count {
            picks = picks.flatMap { pick in
                pool.filter { candidate in candidate.id > pick.last?.id ?? Int.min }.map { pick + [$0] }
            }
        }
        var seen = Set<[String]>()
        return picks.filter { seen.insert($0.map { appearance($0, in: game) }.sorted()).inserted }.prefix(40)
            .map { EffectAim(effect: effect, permanents: $0.map(\.id)) }
    }
}
