import Foundation

// Karty a zóny: lízání, zahazování, příchod na bojiště a odchod z něj.

extension EngineGame {
    // MARK: - Karty a zóny

    /// `drawStep`: první líznutí v kroku lízání (Notion Thief ho nenahrazuje). `replacedBy`: Notion Thiefy, které už
    /// tohle líznutí jednou nahradily (CR 614.5: náhrada se na stejnou událost ani na její náhradu znovu neuplatní;
    /// bez toho by se dva Thiefy u různých hráčů přehazovaly donekonečna).
    func draw(_ seat: Int, _ count: Int, drawStep: Bool = false, replacedBy: Set<Int> = []) {
        guard players[seat].alive else { return }
        var drawn = 0
        for number in 0..<max(0, count) {
            // Notion Thief: „if an opponent would draw a card except the first one they draw in each of their draw steps,
            // instead that player skips that draw and you draw a card“ (náhradní efekt, CR 614).
            if !(drawStep && number == 0),
               let thief = battlefield.first(where: {
                   $0.controller != seat && players[$0.controller].alive && cards[$0.card].stealsDraws && !replacedBy.contains($0.id)
               }) {
                note(thief.controller, "\(cards[thief.card].name): lízne místo soupeře")
                draw(thief.controller, 1, replacedBy: replacedBy.union([thief.id]))
                continue
            }
            drawn += 1
            guard let card = players[seat].library.popLast() else {
                eliminate(seat, .decked)
                return
            }
            players[seat].hand.append(card)
            players[seat].cardsDrawn += 1
            if cards[card].support == .none && !cards[card].isLand { touch(seat, card) }
        }
        let before = players[seat].drawnThisTurn
        players[seat].drawnThisTurn += max(0, drawn)
        if before < 2 && players[seat].drawnThisTurn >= 2 { trigger(.secondDraw, of: seat) }
        if drawn > 0 {
            trigger(.drawCard, of: seat)
            triggerOpponents(.opponentDraws, of: seat, times: drawn)
        }
    }

    func gainLife(_ seat: Int, _ amount: Int) {
        guard amount > 0, players[seat].alive else { return }
        var amount = amount
        for permanent in battlefield where permanent.controller == seat {
            amount += cards[permanent.card].lifeBonus
        }
        for permanent in battlefield where permanent.controller == seat && cards[permanent.card].lifeDoubler {
            amount *= 2
        }
        players[seat].life += min(amount, 1000)
        if lifeStatics { refreshStatics() }
        trigger(.gainLife, of: seat)
    }

    /// Zahodí karty, které hráč potřebuje nejmíň: přebytečné země, jinak nejdražší kartu.
    func discard(_ seat: Int, _ count: Int) {
        for _ in 0..<count {
            guard !players[seat].hand.isEmpty else { return }
            let hand = players[seat].hand
            let landsInHand = hand.filter { cards[$0].isLand }.count
            let landsInPlay = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            var pick = 0
            if landsInHand > 1 && landsInPlay + landsInHand > 7, let land = hand.firstIndex(where: { cards[$0].isLand }) {
                pick = land
            } else {
                var worst = -1
                for (index, card) in hand.enumerated() where !cards[card].isLand && cards[card].manaValue > worst {
                    worst = cards[card].manaValue
                    pick = index
                }
            }
            note(seat, "odhazuje \(cards[players[seat].hand[pick]].name)")
            players[seat].graveyard.append(players[seat].hand.remove(at: pick))
            discarded(seat)
        }
    }

    /// Do záznamu: ruce, stůl a země všech hráčů na začátku tahu (po líznutí).
    func snapshotTurn() {
        guard let last = log?.indices.last else { return }
        log?[last].hands = players.map { $0.alive ? $0.hand.map { cards[$0].name } : [] }
        log?[last].boards = players.indices.map { seat in
            battlefield.filter { $0.controller == seat && !$0.types.contains(.land) }.map { permanent in
                let name = cards[permanent.card].name
                return permanent.isCreature ? "\(name) \(permanent.power)/\(permanent.toughness)" : name
            }
        }
        log?[last].lands = players.indices.map { seat in
            battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
        }
    }

    func index(of id: Int) -> Int? {
        battlefield.firstIndex { $0.id == id }
    }

    /// Permanent přijde na bojiště: spouštěče příchodu, landfall, kombinace.
    @discardableResult
    func enter(
        _ card: Int, controller: Int, owner: Int? = nil, tapped: Bool = false, commanderSlot: Int? = nil,
        token: Bool = false, x: Int = 0, attachTo: Int? = nil
    ) -> Int {
        var card = card
        let printed = card
        if token { players[controller].createdTokenThisTurn = true }
        if let source = cards[card].clone {
            // Klon: kopie nejsilnějšího vhodného permanentu; bez něj přijde jako 0/0 a hned umře.
            if let copy = cloneTarget(controller, source) {
                cards.append(cards[copy.card])
                card = cards.count - 1
                cards[card].cascade = false
                cards[card].clone = nil
            }
        }
        let model = cards[card]
        if !token { touch(controller, printed) }
        var permanent = Permanent(
            id: nextId, card: card, owner: owner ?? controller, controller: controller, types: model.types,
            basePower: model.power, baseToughness: model.toughness, baseKeywords: model.keywords, mana: model.mana
        )
        nextId += 1
        permanent.isToken = token
        permanent.commanderSlot = commanderSlot
        permanent.sacForMana = model.sacrificeForMana
        permanent.protection = model.protectionColors
        permanent.tapped = tapped || landEntersTapped(controller, card)
        if printed != card { permanent.printed = printed }
        if model.isCreature, battlefield.contains(where: { $0.controller != controller && cards[$0.card].opponentsEnterTapped }) {
            permanent.tapped = true
        }
        permanent.loyalty = model.chapters.isEmpty ? model.loyalty : 0
        permanent.attachedTo = attachTo
        if model.choosesCreatureType { permanent.chosenType = favoriteCreatureType(controller) }
        if entersTappedByEffect(permanent, controller: controller) { permanent.tapped = true }
        permanent.counters -= model.enterMinusCounters
        if printed != card, cards[printed].cloneCounters > 0 { permanent.counters += cards[printed].cloneCounters }
        permanent.named = model.enterNamed
        if let counters = model.enterCounters {
            permanent.counters += boostedCounters(amountValue(counters, x: x, controller: controller), controller: controller, creature: permanent.isCreature)
        }
        if model.isCreature {
            for other in battlefield where other.controller == controller {
                guard let tribe = cards[other.card].tribeEnterBonus, model.isType(tribe) else { continue }
                let already = battlefield.filter { $0.controller == controller && $0.isCreature && cards[$0.card].isType(tribe) }.count
                permanent.counters += boostedCounters(already, controller: controller, creature: true)
            }
            // Dearly Departed: „as long as ~ is in your graveyard, each Human creature you control enters with an additional +1/+1 counter“.
            for dead in players[controller].graveyard {
                guard let tribe = cards[dead].graveyardEnterCounter, model.isType(tribe) else { continue }
                permanent.counters += boostedCounters(1, controller: controller, creature: true)
            }
        }
        applyEnterBonuses(&permanent, controller: controller)
        if !lifeStatics, model.anthems.contains(where: { $0.minLife != nil || $0.lifeAboveStart != nil }) { lifeStatics = true }
        battlefield.append(permanent)
        let id = permanent.id
        refreshStatics()
        // Žetony, se kterými bytost přichází, se taky „pokládají“ (pravidlo 122.6).
        if permanent.isCreature && permanent.counters > 0 { countersPut(on: permanent, permanent.counters) }
        if printed != card {
            note(controller, "\(cards[printed].name) přichází jako kopie \(model.name)")
        } else {
            note(controller, model.isLand ? "země \(model.name)" : "na bojiště přichází \(model.name)")
        }
        if !token { pilot?.played(self, card: printed, seat: controller, how: model.isLand ? "hraje zemi" : "dává na bojiště") }
        push(model.effects(.etb), controller: controller, source: id, x: x)
        if !model.chapters.isEmpty { push(model.chapters[0], controller: controller, source: id) }
        if model.isLand { trigger(.landfall, of: controller) }
        if model.isCreature {
            for other in battlefield where other.controller == controller && other.id != id {
                let source = cards[other.card]
                guard let effects = source.triggers[.creatureEnters] else { continue }
                if let filter = source.entersFilter, !model.isType(filter) { continue }
                push(effects, controller: controller, source: other.id)
            }
        }
        if let entered = battlefield.first(where: { $0.id == id }) { watch(.enters, entered) }
        if model.types.contains(.artifact) { trigger(.artifactEnters, of: controller, except: id) }
        if model.types.contains(.enchantment) { trigger(.enchantmentEnters, of: controller, except: id) }
        checkCombo(controller, resolved: nil)
        return id
    }

    /// Obětování (CR 701.21): spustí „whenever you sacrifice …“ (dívá se zpět v čase, CR 603.10a) a jde do hřbitova.
    func sacrifice(_ id: Int) {
        guard let permanent = battlefield.first(where: { $0.id == id }) else { return }
        watch(.sacrificed, permanent)
        remove(id, to: .graveyard)
    }

    /// Zničení (ne obětování, ne exil): štít regenerace ho nahradí (CR 701.19a). Vrací, jestli permanent opravdu odešel.
    @discardableResult
    func destroy(_ id: Int) -> Bool {
        // Shield žeton (CR 122.1c): místo zničení se sundá.
        if useShield(id) { return false }
        guard let index = index(of: id) else { return false }
        if battlefield[index].regenShields > 0 {
            battlefield[index].regenShields -= 1
            battlefield[index].damage = 0
            battlefield[index].deathtouched = false
            battlefield[index].tapped = true
            battlefield[index].attacking = nil
            battlefield[index].blockedBy = []
            battlefield[index].blocked = false
            for other in battlefield.indices { battlefield[other].blockedBy.removeAll { $0 == id } }
            note(battlefield[index].controller, "\(cards[battlefield[index].card].name) se regeneruje")
            return false
        }
        remove(id, to: .graveyard)
        return true
    }

    /// Odpovídá permanent filtru spouštěče nebo nákladu (typ, podtyp, token)?
    func matches(_ filter: PermanentFilter, _ permanent: Permanent) -> Bool {
        if permanent.emblem { return false }
        let model = cards[permanent.card]
        if filter.any {
            let typeHit = !filter.types.isDisjoint(with: permanent.types)
            let subtypeHit = filter.subtypes.contains(where: model.isType)
            if !(filter.types.isEmpty && filter.subtypes.isEmpty) && !typeHit && !subtypeHit { return false }
        } else {
            if !permanent.types.isSuperset(of: filter.types) { return false }
            if !filter.subtypes.allSatisfy(model.isType) { return false }
        }
        if filter.nontoken && permanent.isToken { return false }
        if filter.tokenOnly && !permanent.isToken { return false }
        if filter.legendary && !cards[permanent.card].legendary { return false }
        if filter.historic && !(cards[permanent.card].legendary || permanent.types.contains(.artifact) || cards[permanent.card].subtypes.contains("saga")) {
            return false
        }
        if filter.commander && permanent.commanderSlot == nil { return false }
        if let maximum = filter.maxValue, cards[permanent.card].manaValue > maximum { return false }
        if !filter.keywords.isEmpty && !permanent.keywords.isSuperset(of: filter.keywords) { return false }
        if let minimum = filter.minValue, permanent.isToken || cards[permanent.card].manaValue < minimum { return false }
        if filter.colors != 0 && cards[permanent.card].colors & filter.colors == 0 { return false }
        if filter.countersOnly && permanent.counters <= 0 { return false }
        if let power = filter.exactPower, permanent.power != power { return false }
        if let toughness = filter.exactToughness, permanent.toughness != toughness { return false }
        if filter.excludedSubtypes.contains(where: model.isType) || !filter.excludedTypes.isDisjoint(with: permanent.types) { return false }
        return true
    }

    /// Obecné spouštěče (`Watch`) ostatních permanentů na událost `permanent`u.
    func watch(_ event: Watch.Event, _ permanent: Permanent) {
        for other in battlefield where players[other.controller].alive {
            for (number, watch) in cards[other.card].watches.enumerated() where watch.event == event {
                if watch.selfOnly {
                    guard other.id == permanent.id else { continue }
                } else {
                    if watch.filter.other && other.id == permanent.id { continue }
                    var filter = watch.filter
                    if filter.subtypes == [chosenTypeMarker] {
                        guard let chosen = other.chosenType else { continue }
                        filter.subtypes = [chosen]
                    }
                    guard matches(filter, permanent) else { continue }
                    switch watch.whose {
                    case .you: if permanent.controller != other.controller { continue }
                    case .opponent: if permanent.controller == other.controller { continue }
                    case .any: break
                    }
                }
                if watch.batch && !batchFired.insert(other.id * 64 + number).inserted { continue }
                if watch.oncePerTurn {
                    guard let index = index(of: other.id), battlefield[index].triggeredThisTurn.insert(number).inserted else { continue }
                }
                let x = watch.x.map { $0 == .power ? max(0, permanent.power) : max(0, permanent.toughness) } ?? 0
                push(watch.effects, controller: other.controller, source: watch.eventSource ? permanent.id : other.id, x: x)
            }
        }
    }

    /// Permanent opustí bojiště. Velitel jde do zóny velitele, žeton zmizí, umírající bytost spustí „dies“.
    func remove(_ id: Int, to destination: Destination) {
        guard let position = index(of: id) else { return }
        // Unearth (CR 702.84a): kdyby odcházela jinam než do exilu, jde do exilu.
        var destination = battlefield[position].exileAtEnd && !battlefield[position].isToken ? .exile : destination
        // Nahrazení umření (Kalitas, Lorcan): místo hřbitova exil, případně efekt pro ovladatele nahrazení.
        if destination == .graveyard, let replaced = deathReplacement(for: battlefield[position]) {
            destination = .exile
            if !replaced.effects.isEmpty { push(replaced.effects, controller: replaced.controller, source: nil) }
        }
        let permanent = battlefield.remove(at: position)
        let model = cards[permanent.card]
        note(permanent.controller, "z bojiště odchází \(model.name)")
        defer {
            for held in permanent.holding where players[held.seat].alive {
                enter(held.card, controller: held.seat)
                note(held.seat, "vrací se \(cards[held.card].name)")
            }
        }
        var orphans: [Int] = []
        for index in battlefield.indices where battlefield[index].attachedTo == id {
            if destination == .graveyard && permanent.isCreature {
                push(cards[battlefield[index].card].effects(.hostDies), controller: battlefield[index].controller, source: battlefield[index].id)
            }
            battlefield[index].attachedTo = nil
            if cards[battlefield[index].card].isAura { orphans.append(battlefield[index].id) }
        }
        if !permanent.isToken, players[permanent.owner].alive {
            if let slot = permanent.commanderSlot {
                players[permanent.owner].inCommandZone[slot] = true
            } else {
                switch destination {
                case .graveyard: players[permanent.owner].graveyard.append(permanent.printed ?? permanent.card)
                case .hand: players[permanent.owner].hand.append(permanent.printed ?? permanent.card)
                case .exile, .nowhere: break
                }
            }
        }
        // Sloučený permanent (mutate): ostatní jeho karty jdou do téže zóny (CR 725.4), i když je nahoře token.
        if players[permanent.owner].alive {
            switch destination {
            case .graveyard: players[permanent.owner].graveyard += permanent.mergedCards
            case .hand: players[permanent.owner].hand += permanent.mergedCards
            case .exile, .nowhere: break
            }
        }
        if destination == .graveyard && permanent.isCreature && permanent.commanderSlot != nil {
            for other in battlefield where other.controller != permanent.controller && players[other.controller].alive {
                if let effects = cards[other.card].triggers[.opponentCommanderDies] { push(effects, controller: other.controller, source: other.id) }
            }
        }
        if destination == .graveyard { watch(.dies, permanent) }
        watch(.leaves, permanent)
        if !model.leavesEffects.isEmpty, players[permanent.controller].alive {
            push(model.leavesEffects, controller: permanent.controller, source: nil)
        }
        if destination == .graveyard && permanent.isCreature && model.effects(.dies).contains(.tuckSelf), !permanent.isToken,
           let position = players[permanent.owner].graveyard.lastIndex(of: permanent.printed ?? permanent.card) {
            // „Put it on the bottom of its owner's library“: karta z hřbitova dospod knihovny.
            players[permanent.owner].library.insert(players[permanent.owner].graveyard.remove(at: position), at: 0)
        }
        if destination == .graveyard && permanent.isCreature && players[permanent.controller].alive {
            push(model.effects(.dies), controller: permanent.controller, source: nil)
            for other in battlefield where other.controller == permanent.controller {
                let source = cards[other.card]
                guard let effects = source.triggers[.creatureDies] else { continue }
                if let filter = source.diesFilter, !model.isType(filter) { continue }
                // X spouštěče = síla umírající bytosti (Kresh: „where X is that creature's power“).
                push(effects, controller: permanent.controller, source: other.id, x: max(0, permanent.power))
            }
            // Avacyn, Angel of Horror: karta se vrátí na začátku dalšího end stepu pod kontrolu hráče s Avacyn.
            if !permanent.isToken, permanent.commanderSlot == nil,
               model.returnsDying || battlefield.contains(where: { $0.controller == permanent.controller && cards[$0.card].returnsDying }),
               let position = players[permanent.owner].graveyard.lastIndex(of: permanent.printed ?? permanent.card) {
                players[permanent.owner].graveyard.remove(at: position)
                delayedReturns.append(DelayedReturn(card: permanent.printed ?? permanent.card, seat: permanent.controller))
            }
            // Persist (bez -1/-1 žetonu) a undying (bez +1/+1 žetonu): vrátí se s žetonem.
            let back = !permanent.isToken && permanent.commanderSlot == nil
                && (permanent.baseKeywords.contains(.persist) && permanent.counters >= 0
                    || permanent.baseKeywords.contains(.undying) && permanent.counters <= 0)
            if back, let position = players[permanent.owner].graveyard.lastIndex(of: permanent.printed ?? permanent.card) {
                players[permanent.owner].graveyard.remove(at: position)
                let returned = enter(permanent.printed ?? permanent.card, controller: permanent.owner)
                if let index = index(of: returned) { battlefield[index].counters = permanent.baseKeywords.contains(.persist) ? -1 : 1 }
                refreshStatics()
            }
        }
        for orphan in orphans { remove(orphan, to: .graveyard) }
        refreshStatics()
    }

    /// Trvalé bonusy: lordi a připojené aury a vybavení. Volá se po každé změně bojiště.
    /// Oddanost (CR 700.5): barevné symboly v manových cenách permanentů hráče, které mají některou z barev
    /// (hybridní symbol jednou).
    func devotion(_ seat: Int, to colors: ManaMask) -> Int {
        battlefield.filter { $0.controller == seat && !$0.faceDown && !$0.emblem }.reduce(0) { sum, permanent in
            sum + cards[permanent.printed ?? permanent.card].cost.colored.filter { $0 & colors != 0 }.count
        }
    }
}
