import Foundation

// Zásobník: spouštěče, seslání a vyhodnocení.

extension EngineGame {
    // MARK: - Zásobník

    func push(_ effects: [Effect], controller: Int, source: Int?, x: Int = 0) {
        guard !effects.isEmpty, players[controller].alive else { return }
        // Permanent bez schopností (vrstva 6) nespouští vlastní spouštěné schopnosti.
        if layeredHosts, let source, let permanent = battlefield.first(where: { $0.id == source }), permanent.abilitiesLost { return }
        stack.append(StackItem(uid: nextId, controller: controller, card: nil, effects: effects, source: source, x: x))
        nextId += 1
    }

    /// Spouštěče daného druhu na všech permanentech hráče.
    /// Spouštěče všech hráčů na krok aktivního hráče: `each` u každého, `opponents` jen u jeho soupeřů.
    func triggerAll(_ each: TriggerEvent, opponents: TriggerEvent, active: Int) {
        for permanent in battlefield where players[permanent.controller].alive {
            let model = cards[permanent.card]
            if let effects = model.triggers[each] { push(effects, controller: permanent.controller, source: permanent.id) }
            if permanent.controller != active, let effects = model.triggers[opponents] {
                push(effects, controller: permanent.controller, source: permanent.id)
            }
        }
    }

    /// Spouštěč permanentů soupeřů hráče `seat` („whenever an opponent draws / discards a card“), `times`krát.
    func triggerOpponents(_ event: TriggerEvent, of seat: Int, times: Int = 1) {
        for permanent in battlefield where permanent.controller != seat && players[permanent.controller].alive {
            guard let effects = cards[permanent.card].triggers[event] else { continue }
            for _ in 0..<times { push(effects, controller: permanent.controller, source: permanent.id) }
        }
    }

    /// Hráč odhodil kartu (i cyklením): „whenever you discard“ a „whenever an opponent discards“.
    func discarded(_ seat: Int, count: Int = 1) {
        for _ in 0..<count { trigger(.discard, of: seat) }
        triggerOpponents(.opponentDiscards, of: seat, times: count)
    }

    func trigger(_ event: TriggerEvent, of seat: Int, except: Int? = nil) {
        for permanent in battlefield where permanent.controller == seat && permanent.id != except {
            if let effects = cards[permanent.card].triggers[event] { push(effects, controller: seat, source: permanent.id) }
        }
    }

    /// Zaplatí a dá kouzlo na zásobník (bez vyhodnocení). `false` = nejde zaplatit.
    func putOnStack(
        _ seat: Int, card: Int, handIndex: Int?, commanderSlot: Int?, x: Int, mode: Int, counterTarget: Int? = nil,
        free: Bool = false, graveyardIndex: Int? = nil, exileIndex: Int? = nil, fromTop: Bool = false, faceDown: Bool = false,
        adventure: Bool = false, prepared: Int? = nil, mutateOnto: Int? = nil, kicked: Bool = false, alternative: Bool = false
    ) -> Bool {
        if kicked && cards[card].kicker == nil { return false }
        if mutateOnto != nil && cards[card].mutate == nil { return false }
        if alternative && (cards[card].altCost == nil || handIndex == nil) { return false }
        // Adventure (CR 715.3) a kopie prepare kouzla (CR 723.3c): kouzlo má jen vlastnosti druhé poloviny karty.
        let adventureSide = adventure || prepared != nil ? side(card) : nil
        if (adventure || prepared != nil) && adventureSide == nil { return false }
        if let prepared {
            guard let index = index(of: prepared), battlefield[index].prepared, battlefield[index].controller == seat else { return false }
        }
        // Lícem dolů je to bezbarvé bezejmenné kouzlo bytosti 2/2 bez schopností (CR 708.4).
        let model = faceDown ? EngineCard.faceDown(ward: false) : cards[adventureSide ?? card]
        let tax = commanderSlot.map { 2 * players[seat].commanderCasts[$0] } ?? 0
        let free = free || exileIndex.map { players[seat].playable[$0].free } ?? false
        let cost = faceDown ? EngineCost(generic: 3)
            : alternative ? cards[card].altCost!.cost
            : mutateOnto != nil ? cards[card].mutate!
            : graveyardIndex != nil ? (model.flashback ?? model.cost)
            : spellCost(seat, adventureSide ?? card, fromHand: handIndex != nil && prepared == nil)
        // Convoke: kolik obecné many zaplatí bytosti (ty se klepnou až po zaplacení zbytku).
        let convoked = !free && graveyardIndex == nil && !faceDown && model.convoke
            ? spellCost(seat, adventureSide ?? card, fromHand: handIndex != nil, convoke: false).generic - cost.generic : 0
        // Kicker se platí navíc i ke kouzlu zdarma (CR 118.9d).
        let kickerCost = kicked ? cards[card].kicker : nil
        if let kickerCost, free {
            guard pay(seat, kickerCost) else { return false }
        }
        guard free || pay(seat, kickerCost.map { cost + $0 } ?? cost, extra: tax + x) else { return false }
        for id in convokers(seat).prefix(max(0, convoked)) {
            if let index = index(of: id) { battlefield[index].tapped = true }
        }
        if let prepared {
            // CR 723.3c: seslání kopie permanent „odpřipraví“.
            if let index = index(of: prepared) { battlefield[index].prepared = false }
        } else if let graveyardIndex {
            players[seat].graveyard.remove(at: graveyardIndex)
        } else if let exileIndex {
            players[seat].playable.remove(at: exileIndex)
        } else if fromTop {
            players[seat].library.removeLast()
        } else if let handIndex {
            players[seat].hand.remove(at: handIndex)
        } else if let commanderSlot {
            players[seat].inCommandZone[commanderSlot] = false
            players[seat].commanderCasts[commanderSlot] += 1
        }
        players[seat].spellsCast += 1
        if faceDown { cards.append(model) }
        players[seat].castThisTurn.append(faceDown ? cards.count - 1 : adventureSide ?? card)
        let stormCount = spellsThisTurn
        spellsThisTurn += 1
        if !model.isCreature {
            players[seat].noncreatureCastThisTurn += 1
            if battlefield.contains(where: { cards[$0.card].anthems.contains { $0.minNoncreatureCasts != nil } }) { refreshStatics() }
        }
        if !model.castExtra.isEmpty { payExtra(model.castExtra, seat: seat, source: nil) }
        if alternative, let alt = cards[card].altCost {
            payExtra(alt.extra, seat: seat, source: nil)
            note(seat, "platí alternativní cenu")
        }
        touch(seat, card)
        if !model.isCreature {
            for index in battlefield.indices where battlefield[index].controller == seat && battlefield[index].has(.prowess) {
                battlefield[index].tempPower += 1
                battlefield[index].tempToughness += 1
            }
        }
        let effects = (model.modes.indices.contains(mode) ? model.modes[mode] : []) + (kicked ? model.kickedEffects : [])
        stack.append(StackItem(
            uid: nextId, controller: seat, card: prepared != nil ? adventureSide : card, effects: effects, source: nil, x: x,
            commanderSlot: commanderSlot, counterTarget: counterTarget, exileAfter: graveyardIndex != nil || prepared != nil,
            faceDown: faceDown, adventure: adventure, copy: prepared != nil, mutateOnto: mutateOnto, kicked: kicked
        ))
        nextId += 1
        note(seat, "sesílá \(faceDown ? "kartu lícem dolů" : model.name)\(x > 0 ? " (X = \(x))" : "")")
        pilot?.played(self, card: card, seat: seat, how: "sesílá")
        for permanent in battlefield {
            let source = cards[permanent.card]
            if permanent.controller != seat {
                if let effects = source.triggers[.opponentCasts] { push(effects, controller: permanent.controller, source: permanent.id) }
                for watch in source.castWatches where watch.anyPlayer && watch.filter.matches(model) {
                    push(watch.effects, controller: permanent.controller, source: permanent.id)
                }
                continue
            }
            for watch in source.castWatches where watch.filter.matches(model) {
                push(watch.effects, controller: seat, source: permanent.id, x: source.castValueX ? model.manaValue : 0)
            }
            guard let effects = source.triggers[.cast], source.castTriggers(on: model) else { continue }
            if let cap = source.castCounterCap, permanent.counters >= cap { continue }
            // „Your first / second … spell each turn“: kolikáté takové kouzlo hráče v tomto tahu to je.
            if let nth = source.castNth, players[seat].castThisTurn.filter({ source.castTriggers(on: cards[$0]) }).count != nth { continue }
            // „Where X is that spell's mana value“: X spouštěče je hodnota sesílaného kouzla.
            push(effects, controller: seat, source: permanent.id, x: source.castValueX ? model.manaValue : 0)
        }
        if model.cascade { cascade(seat, below: model.manaValue) }
        // Storm: spouštěč, který při vyhodnocení zkopíruje tohle kouzlo za každé dřív seslané v tahu.
        if model.storm && stormCount > 0 { push([.copySpell(stormCount, own: true)], controller: seat, source: nil) }
        return true
    }

    /// Seslání kouzla včetně odpovědí a vyhodnocení.
    @discardableResult
    func cast(
        _ seat: Int, card: Int, handIndex: Int?, commanderSlot: Int?, x: Int = 0, mode: Int = 0, graveyardIndex: Int? = nil,
        exileIndex: Int? = nil, fromTop: Bool = false, faceDown: Bool = false, adventure: Bool = false, prepared: Int? = nil,
        mutateOnto: Int? = nil, kicked: Bool = false, alternative: Bool = false
    ) -> Bool {
        guard putOnStack(
            seat, card: card, handIndex: handIndex, commanderSlot: commanderSlot, x: x, mode: mode, graveyardIndex: graveyardIndex,
            exileIndex: exileIndex, fromTop: fromTop, faceDown: faceDown, adventure: adventure, prepared: prepared,
            mutateOnto: mutateOnto, kicked: kicked, alternative: alternative
        ) else { return false }
        resolveStack()
        return true
    }

    /// Vyhodnocuje zásobník odshora; před každým kouzlem dostanou ostatní šanci odpovědět protikouzlem.
    func resolveStack() {
        while let top = stack.last, !finished {
            stackGuard += 1
            if stackGuard > 400 {
                stack.removeAll()
                break
            }
            if top.card != nil, let response = counterResponse(to: top) {
                if putOnStack(
                    response.seat, card: players[response.seat].hand[response.handIndex], handIndex: response.handIndex,
                    commanderSlot: nil, x: 0, mode: 0, counterTarget: top.uid, alternative: response.alternative
                ) { continue }
            }
            if let shield = protectionResponse(to: top) {
                if putOnStack(
                    shield.seat, card: players[shield.seat].hand[shield.handIndex], handIndex: shield.handIndex,
                    commanderSlot: nil, x: 0, mode: shield.mode
                ) { continue }
            }
            if top.card != nil, let copy = copyResponse(to: top) {
                if putOnStack(
                    top.controller, card: players[top.controller].hand[copy.handIndex], handIndex: copy.handIndex,
                    commanderSlot: nil, x: 0, mode: copy.mode
                ) { continue }
            }
            stack.removeLast()
            batchFired = []
            resolve(top)
            checkState()
        }
        if stack.isEmpty { stackGuard = 0 }
    }

    func resolve(_ item: StackItem) {
        guard players[item.controller].alive else { return }
        let outerAim = aim
        aim = aims?[item.uid]
        defer { aim = outerAim }
        let outerColors = resolvingColors
        resolvingColors = colorsOf(item)
        defer { resolvingColors = outerColors }
        if let pilot {
            pilot.resolving = item.card.map { cards[$0].name }
                ?? item.source.flatMap { id in battlefield.first { $0.id == id } }.map { "schopnost \(cards[$0.card].name)" }
        }
        if let target = item.counterTarget, let position = stack.firstIndex(where: { $0.uid == target }) {
            let spell = stack[position]
            let spec = item.card.flatMap { cards[$0].counter }
            if let price = spec?.unlessPays, pay(spell.controller, EngineCost(generic: price)) {
                note(spell.controller, "platí {\(price)}, kouzlo projde")
            } else {
                stack.remove(at: position)
                note(spell.controller, "kouzlo \(spell.card.map { cards[$0].name } ?? "?") je zrušeno")
                if let card = spell.card, !spell.copy { spellLeavesStack(card, owner: spell.controller, commanderSlot: spell.commanderSlot) }
            }
        }
        guard let card = item.card else {
            apply(item.effects, controller: item.controller, source: item.source, x: item.x)
            return
        }
        let model = cards[card]
        if item.faceDown {
            enterFaceDown(card, controller: item.controller, upCost: model.morph, megamorph: model.megamorph, ward: model.disguise)
            return
        }
        if let target = item.mutateOnto, mutate(card, onto: target, controller: item.controller) { return }
        if item.adventure {
            // CR 715.4: vyhodnocené adventure jde do exilu a bytost z něj jde později seslat.
            apply(item.effects, controller: item.controller, source: nil, x: item.x)
            if players[item.controller].alive {
                players[item.controller].playable.append(
                    PlayableExile(card: card, window: .whileExiled, since: players[item.controller].turns, spellsOnly: true)
                )
            }
            return
        }
        if model.isPermanent {
            var host: Int?
            if model.isAura {
                host = auraHost(for: model, controller: item.controller)
                if host == nil && model.mana.isEmpty {
                    spellLeavesStack(card, owner: item.controller, commanderSlot: item.commanderSlot)
                    return
                }
            }
            let id = enter(card, controller: item.controller, commanderSlot: item.commanderSlot, x: item.x, attachTo: host)
            if item.kicked && !model.kickedEnters.isEmpty { push(model.kickedEnters, controller: item.controller, source: id) }
        } else {
            apply(item.effects, controller: item.controller, source: nil, x: item.x)
            if !item.exileAfter { spellLeavesStack(card, owner: item.controller, commanderSlot: item.commanderSlot) }
            checkCombo(item.controller, resolved: card)
        }
    }

    private func spellLeavesStack(_ card: Int, owner: Int, commanderSlot: Int?) {
        guard players[owner].alive else { return }
        if let commanderSlot {
            players[owner].inCommandZone[commanderSlot] = true
        } else {
            players[owner].graveyard.append(card)
        }
    }

    /// Kombinace dvou karet: všechny kusy na bojišti (nebo právě vyhodnocené kouzlo) = výhra.
    func checkCombo(_ seat: Int, resolved: Int?) {
        guard !finished, players[seat].alive else { return }
        for combo in players[seat].combos {
            let complete = combo.allSatisfy { piece in
                piece == resolved || battlefield.contains { $0.controller == seat && $0.card == piece }
            }
            guard complete else { continue }
            note(seat, "skládá kombinaci a vyhrává")
            comboWin = true
            for other in opponents(of: seat) { eliminate(other, .combo) }
            return
        }
    }
}
