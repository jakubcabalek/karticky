import Foundation

// Trvalé bonusy a pravidla z karet na stole, přepočítané po každé změně bojiště.

extension EngineGame {
    func refreshStatics() {
        // Bůh je bytost, jen když má hráč dost oddanosti (CR 700.5, 205.1b).
        for index in battlefield.indices {
            guard let god = cards[battlefield[index].card].devotionCreature else { continue }
            if devotion(battlefield[index].controller, to: god.colors) >= god.minimum {
                battlefield[index].types.insert(.creature)
            } else {
                battlefield[index].types.remove(.creature)
            }
        }
        for index in battlefield.indices {
            battlefield[index].bonusPower = 0
            battlefield[index].bonusToughness = 0
            battlefield[index].bonusKeywords = []
            battlefield[index].lostKeywords = []
            battlefield[index].tappedKeywords = []
            battlefield[index].untappedKeywords = []
            battlefield[index].bonusMana = []
            battlefield[index].pacified = false
            battlefield[index].attackLocked = false
            battlefield[index].blockLocked = false
            battlefield[index].bonusWard = 0
            for held in battlefield[index].untilNextTurn {
                battlefield[index].bonusPower -= held.hold.power
                battlefield[index].bonusToughness -= held.hold.toughness
                if held.hold.pacify { battlefield[index].pacified = true }
            }
        }
        // Anger: „as long as ~ is in your graveyard and you control a Mountain, creatures you control have haste“.
        for seat in players.indices where players[seat].alive {
            for dead in players[seat].graveyard {
                guard let grant = cards[dead].graveyardGrant else { continue }
                if let land = grant.needsLand, !battlefield.contains(where: { $0.controller == seat && cards[$0.card].isType(land) }) { continue }
                for index in battlefield.indices where battlefield[index].controller == seat && battlefield[index].isCreature {
                    battlefield[index].bonusKeywords.formUnion(grant.keywords)
                }
            }
        }
        // Vrstvy 4, 6 a 7b (CR 613): aury a vybavení, které hostiteli nastaví základní sílu, vezmou schopnosti
        // nebo z něj udělají zemi. Spočítá se dřív než ostatní statické efekty, aby bytost bez schopností nedávala bonusy.
        if layeredHosts {
            for index in battlefield.indices {
                battlefield[index].setPower = nil
                battlefield[index].setToughness = nil
                battlefield[index].lostAbilities = false
                battlefield[index].imprisoned = false
            }
        }
        layeredHosts = false
        for source in battlefield.indices {
            guard let host = battlefield[source].attachedTo, let attach = cards[battlefield[source].card].attach,
                  attach.basePower != nil || attach.baseToughness != nil || attach.losesAbilities || attach.imprison,
                  let index = index(of: host) else { continue }
            layeredHosts = true
            if let power = attach.basePower { battlefield[index].setPower = power }
            if let toughness = attach.baseToughness { battlefield[index].setToughness = toughness }
            if attach.losesAbilities { battlefield[index].lostAbilities = true }
            if attach.imprison { battlefield[index].imprisoned = true }
        }
        combatRuleHosts = battlefield.contains { !cards[$0.card].combatRules.isEmpty }
        refreshAttackLocks()
        for source in battlefield.indices where cards[battlefield[source].card].hasStatics && !battlefield[source].abilitiesLost {
            let permanent = battlefield[source]
            let model = cards[permanent.card]
            for anthem in model.anthems {
                let seat = permanent.controller
                if let minimum = anthem.minLife, players[seat].life < minimum { continue }
                if let above = anthem.lifeAboveStart, players[seat].life < startingLife + above { continue }
                if anthem.needsCommander && !battlefield.contains(where: { $0.controller == seat && $0.commanderSlot != nil }) { continue }
                if let what = anthem.minCount {
                    var have = count(what, for: seat)
                    if anthem.minCountOthers, case .permanents(let filter) = what, matches(filter, permanent) { have -= 1 }
                    if have < anthem.minCountValue { continue }
                }
                if let casts = anthem.minNoncreatureCasts, players[seat].noncreatureCastThisTurn < casts { continue }
                if anthem.yourTurnOnly && active != seat { continue }
                if let general = anthem.general, !allows(general, seat: seat) { continue }
                if let state = anthem.sourceState, !sourceIs(state, permanent) { continue }
                for index in battlefield.indices where battlefield[index].isCreature {
                    switch anthem.scope {
                    case .yours: if battlefield[index].controller != seat { continue }
                    case .opponents: if battlefield[index].controller == seat { continue }
                    case .all: break
                    }
                    if anthem.othersOnly && index == source { continue }
                    if anthem.selfOnly && index != source { continue }
                    if anthem.flyingOnly && !battlefield[index].keywords.contains(.flying) { continue }
                    if anthem.tokensOnly && !battlefield[index].isToken { continue }
                    if anthem.attackingOnly && battlefield[index].attacking == nil { continue }
                    if anthem.colorlessOnly && cards[battlefield[index].card].colors & ManaBit.anyColor != 0 { continue }
                    if let kind = anthem.kind, !matches(kind, battlefield[index]) { continue }
                    if anthem.countersOnly && battlefield[index].counters <= 0 { continue }
                    if var subtype = anthem.subtype {
                        if subtype == chosenTypeMarker {
                            guard let chosen = permanent.chosenType else { continue }
                            subtype = chosen
                        }
                        if !cards[battlefield[index].card].isType(subtype) { continue }
                    }
                    if anthem.tappedOnly {
                        battlefield[index].tappedKeywords.formUnion(anthem.keywords)
                        continue
                    }
                    if anthem.untappedOnly {
                        battlefield[index].untappedKeywords.formUnion(anthem.keywords)
                        continue
                    }
                    if let mana = anthem.mana, battlefield[index].mana.isEmpty { battlefield[index].bonusMana = [mana] }
                if battlefield[index].imprisoned { continue }
                    if let ward = anthem.ward { battlefield[index].bonusWard = max(battlefield[index].bonusWard, ward) }
                    battlefield[index].bonusPower += anthem.power
                    battlefield[index].bonusToughness += anthem.toughness
                    battlefield[index].bonusKeywords.formUnion(anthem.keywords)
                    battlefield[index].lostKeywords.formUnion(anthem.removesKeywords)
                }
            }
            if let name = model.namedScaling, permanent.isCreature {
                let value = permanent.named[name] ?? 0
                battlefield[source].bonusPower += value
                battlefield[source].bonusToughness += value
            }
            if let scaling = model.scaling, permanent.isCreature {
                var number = count(scaling.count, for: permanent.controller)
                // „For each other …“: zdroj sám se nepočítá.
                switch scaling.count {
                case .permanents(let filter), .allPermanents(let filter):
                    if filter.other && matches(filter, permanent) { number -= 1 }
                default: break
                }
                let value = scaling.multiplier * number
                if scaling.power { battlefield[source].bonusPower += value }
                if scaling.toughness { battlefield[source].bonusToughness += value }
            }
            if let attach = model.attach, let host = permanent.attachedTo, let index = index(of: host) {
                battlefield[index].bonusPower += attach.power
                battlefield[index].bonusToughness += attach.toughness
                battlefield[index].bonusKeywords.formUnion(attach.keywords)
                if battlefield[index].mana.isEmpty || battlefield[index].imprisoned { battlefield[index].bonusMana += attach.mana }
                if attach.pacify { battlefield[index].pacified = true }
            }
        }
    }
}
