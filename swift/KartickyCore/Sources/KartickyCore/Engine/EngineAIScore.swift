import Foundation

// Pilot: kolik stojí za to zahrát dané efekty právě teď.

extension EngineGame {
    /// Skóre jednoho režimu kouzla; `nil` = teď nemá smysl (není cíl, není důvod).
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func score(_ effects: [Effect], seat: Int, x: Int, precombat: Bool) -> Double? {
        var total = 0.0
        var useful = false
        func amount(_ value: Amount) -> Int { amountValue(value, x: x, controller: seat) }
        let myCreatures = battlefield.filter { $0.controller == seat && $0.isCreature }
        for effect in effects {
            var value: Double?
            switch effect {
            case .draw(let count):
                value = amount(count) >= 1 ? 55 + 3 * Double(amount(count)) : nil
            case .eachPlayerDraws: value = 40
            case .opponentDraws(let count):
                // Karty pro soupeře jsou cena: Secret Rendezvous je slabší než stejné líznutí jen pro mě.
                total -= 6 * Double(amount(count))
            case .rampLand: value = 95
            case .landToHand:
                value = players[seat].hand.contains { cards[$0].isLand } ? 60 : 90
            case .landFromHand:
                value = players[seat].hand.contains { cards[$0].isLand } ? 50 : nil
            case .treasure: value = 50
            case .tutor: value = 70
            case .destroy(let filter, let exile, _):
                let threat = bestTargetThreat(seat, filter: filter, destroy: !exile)
                if threat < Self.removalThreshold { return nil }
                value = 50 + threat
            case .flicker(let flicker):
                let picks = flickerTargets(seat, flicker, source: nil)
                guard !picks.isEmpty else { return nil }
                value = picks.map(\.value).reduce(0, +)
            case .exileUntilLeaves(let filter):
                // Jako vyhoštění, jen o něco slabší: zdroj jde zničit a karta se vrátí.
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 45 + threat
            case .bounce(let filter):
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold + 1.5 { return nil }
                value = 45 + threat
            case .steal(let filter):
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 60 + threat
            case .weaken(let count):
                guard let id = bestKill(seat, filter: .creature, damage: amount(count), minimumThreat: Self.removalThreshold, toughnessOnly: true),
                      let target = battlefield.first(where: { $0.id == id })
                else { return nil }
                value = 50 + threat(target)
            case .damage(let count, let target):
                let damage = amount(count)
                let lethal = opponents(of: seat).contains { players[$0].life <= damage }
                switch target {
                case .player:
                    value = lethal ? 200 : 15
                case .creature(let filter):
                    guard let id = bestKill(seat, filter: filter, damage: damage, minimumThreat: Self.removalThreshold),
                          let victim = battlefield.first(where: { $0.id == id })
                    else { return nil }
                    value = 50 + threat(victim)
                case .any:
                    if lethal {
                        value = 200
                    } else if let walker = bestPlaneswalkerKill(seat, damage: damage) {
                        value = 50 + walker.value
                    } else if let id = bestKill(seat, filter: .creature, damage: damage, minimumThreat: Self.removalThreshold),
                              let victim = battlefield.first(where: { $0.id == id }) {
                        value = 50 + threat(victim)
                    } else {
                        value = 15
                    }
                }
            case .bite(let fight):
                guard let mine = myCreatures.max(by: { $0.power < $1.power }), mine.power > 0,
                      let id = bestKill(seat, filter: .creature, damage: mine.power, minimumThreat: Self.removalThreshold, deathtouch: mine.has(.deathtouch)),
                      let victim = battlefield.first(where: { $0.id == id })
                else { return nil }
                if fight && victim.power >= mine.toughness && threat(victim) < threat(mine) { return nil }
                value = 50 + threat(victim)
            case .edict:
                let worth = opponents(of: seat).contains { other in
                    battlefield.contains { $0.controller == other && $0.isCreature && threat($0) >= 3 }
                }
                if !worth { return nil }
                value = 45
            case .destroyAll(let filter, _, let oneSided), .bounceAll(let filter, let oneSided):
                if filter.types == .land { return nil }
                let theirs = opponents(of: seat).map { boardValue($0, filter: filter) }.max() ?? 0
                let mine = oneSided ? 0 : boardValue(seat, filter: filter)
                if theirs - mine < 6 { return nil }
                value = 90
            case .exileByParity:
                if bestParity(seat).gain < 6 { return nil }
                value = 90
            case .damageAllCreatures(let count, let filter, let oneSided):
                let damage = amount(count)
                func loss(_ player: Int) -> Double {
                    battlefield.filter { $0.controller == player && $0.isCreature && matches(filter, $0) && $0.toughness - $0.damage <= damage && !$0.has(.indestructible) }
                        .reduce(0) { $0 + threat($1) }
                }
                let theirs = opponents(of: seat).map(loss).max() ?? 0
                let mine = oneSided ? 0 : loss(seat)
                if theirs - mine < 5 { return nil }
                value = 85
            case .weakenAll(let count, let oneSided):
                let drop = amount(count)
                func loss(_ player: Int) -> Double {
                    battlefield.filter { $0.controller == player && $0.isCreature && $0.toughness <= drop }.reduce(0) { $0 + threat($1) }
                }
                let theirs = opponents(of: seat).map(loss).max() ?? 0
                let mine = oneSided ? 0 : loss(seat)
                if theirs - mine < 5 { return nil }
                value = 85
            case .damageOpponents(let count), .loseLifeOpponents(let count):
                let damage = amount(count)
                value = opponents(of: seat).contains { players[$0].life <= damage } ? 200 : 30 + Double(damage)
            case .loseLifeTarget(let count):
                let damage = amount(count)
                value = opponents(of: seat).contains { players[$0].life <= damage } ? 200 : 20
            case .tokens(let count, let power, _, _, _):
                value = amount(count) >= 1 ? 40 + 3 * Double(amount(count) * max(1, power)) : nil
            case .pump, .pumpSelf:
                let ready = myCreatures.contains { $0.canAct && !$0.tapped }
                if !precombat || !ready { return nil }
                value = 30
            case .tuckSelf, .bounceSelf:
                value = 0
            case .sacrificeSelf:
                value = -10
            case .payThen(let cost, let inner):
                guard canPay(seat, cost), let worth = score(inner, seat: seat, x: x, precombat: precombat) else { return nil }
                value = worth - 3 * Double(cost.total)
            case .regenerateSelf:
                // Štít před bojem: jen jeden a jen když má hráč bytosti, o které může přijít.
                if !precombat || myCreatures.isEmpty || myCreatures.contains(where: { $0.regenShields > 0 }) { return nil }
                value = 22
            case .pumpTeam:
                let ready = myCreatures.filter { $0.canAct && !$0.tapped }.count
                if !precombat || ready < 2 { return nil }
                value = 40 + 3 * Double(ready)
            case .counters:
                if myCreatures.isEmpty { return nil }
                value = 30
            case .raise(let types, let toBattlefield, let anyGraveyard, let filter):
                let seats = anyGraveyard && toBattlefield ? players.indices.filter { players[$0].alive } : [seat]
                guard let pick = graveyardChoice(seats, types: types, permanentOnly: toBattlefield, filter: filter) else { return nil }
                let found = cards[players[pick.seat].graveyard[pick.index]]
                if found.manaValue < 3 && toBattlefield { return nil }
                value = (toBattlefield ? 55 : 35) + Double(found.manaValue)
            case .proliferate:
                let mine = battlefield.filter { $0.controller == seat && ($0.counters > 0 || $0.types.contains(.planeswalker)) }.count
                let poisoned = opponents(of: seat).filter { players[$0].poison > 0 }.count
                if mine + poisoned == 0 { return nil }
                value = 15 + 5 * Double(mine + 2 * poisoned)
            case .livingDeath:
                // Vyplatí se, když mám ve hřbitově o hodně víc bytostí než na stole a soupeři naopak.
                func swing(_ player: Int) -> Int {
                    players[player].graveyard.filter { cards[$0].isCreature }.count
                        - battlefield.filter { $0.controller == player && $0.isCreature }.count
                }
                let mine = swing(seat)
                let theirs = opponents(of: seat).map(swing).max() ?? 0
                if mine < 3 || mine <= theirs + 1 { return nil }
                value = 60 + 6 * Double(mine - max(0, theirs))
            case .massReanimate:
                let creatures = players[seat].graveyard.filter { cards[$0].isCreature }.count
                if creatures < 2 { return nil }
                value = 70 + 5 * Double(creatures)
            case .mill, .opponentsDiscard: value = 20
            case .artifactToken(let count, let kind):
                value = Double(amount(count)) * (kind == .food ? 8 : 12)
            case .scry(let count), .surveil(let count): value = 8 + 3 * Double(count)
            case .millSelf: value = 6
            case .millEach: value = 12
            case .exileGraveyards(let all):
                // Hřbitov soupeře je cenný, když na něm jsou bytosti (reanimace, flashback …); vlastní hřbitov je ztráta.
                let theirs = opponents(of: seat).map { o in players[o].graveyard.filter { cards[$0].isCreature }.count }
                let mine = players[seat].graveyard.filter { cards[$0].isCreature }.count
                value = 5 + 4 * Double(all ? theirs.reduce(0, +) - mine : theirs.max() ?? 0)
            case .extraTurn: value = 75
            case .amass(let count, _): value = 40 + 3 * Double(amount(count))
            case .ringTempts: value = 50
            case .goad(let count):
                let theirs = battlefield.filter { $0.controller != seat && $0.isCreature }.map(\.power).sorted(by: >).prefix(count)
                guard !theirs.isEmpty, aliveCount > 2 else { break }
                value = 30 + Double(theirs.reduce(0, +))
            case .copyToken(let count, let own, _):
                let pool = battlefield.filter { $0.isCreature && !cards[$0.card].legendary && (!own || $0.controller == seat) }
                guard let best = pool.map(threat).max(), best >= 3 else { break }
                value = 45 + best * Double(count)
            case .addMana(let count):
                value = 10 + 5 * Double(amount(count))
            case .loseThirdOfLife:
                // Vyplatí se, když mají soupeři dohromady víc životů než já.
                let theirs = opponents(of: seat).map { players[$0].life }.reduce(0, +)
                value = theirs > players[seat].life * 2 ? 40 : nil
            case .pumpTribe(let subtype, let power, let toughness):
                let tribe = myCreatures.filter { cards[$0.card].isType(subtype) && $0.canAct }.count
                value = precombat && tribe > 0 ? 5 + Double(tribe * (power + toughness)) * 3 : nil
            case .populate:
                value = myCreatures.contains { $0.isToken } ? 35 : nil
            case .graveToTop:
                value = players[seat].graveyard.contains { cards[$0].isCreature } ? 20 : nil
            case .revealUntilLand:
                value = 60
            case .fetchBasic:
                value = 25
            case .ifActiveHasMore:
                value = 20
            case .bounceLandOrSacrifice:
                value = 0
            case .minusCounterNonColor:
                value = 20
            case .doubleStrikeDistinctPowers:
                value = 15
            case .menaceToAttackersOfOpponents:
                value = 10
            case .edictLostLifeGreatestPower:
                let hit = opponents(of: seat).filter { other in players[other].lostLifeThisTurn && battlefield.contains { $0.controller == other && $0.isCreature } }
                value = hit.isEmpty ? nil : 25 + 20 * Double(hit.count)
            case .sacrificeNewTokensAtEnd:
                // Žetony jen na jeden útok: méně než trvalé, a po boji nemají cenu.
                total -= precombat ? 15 : 35
            case .untapCountered:
                value = myCreatures.contains { $0.tapped && $0.counters > 0 } ? 15 : nil
            case .raiseTribe(let subtype):
                value = players[seat].graveyard.contains { cards[$0].isCreature && cards[$0].isType(subtype) } ? 70 : nil
            case .manaFromCounters:
                value = 10
            case .winGame:
                value = 10_000
            case .opponentsDrawYouMatch:
                value = 30 + 10 * Double(opponents(of: seat).count)
            case .raiseMilled:
                value = 60
            case .setBase(let size):
                value = precombat ? 10 + 2 * Double(size) : nil
            case .tapLock(let count):
                let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped }.count
                value = blockers > 0 ? 30 + Double(min(count, blockers)) * 6 : nil
            case .animate:
                // Hodnotí se v `chooseAbility` (záleží na zdroji).
                break
            case .threaten(let filter, let power, _, _):
                // Ukrást se vyplatí jen před útokem a jen něco, co stojí za to.
                guard precombat else { return nil }
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 35 + threat + 2 * Double(power)
            case .fog:
                // Hraje se jen v boji soupeře (`castFogs`).
                return nil
            case .shieldYou:
                // Spouštěč při příchodu (Selfless Squire): malá hodnota, ochrana na zbytek tahu.
                value = 3
            case .protectionFromColor:
                // Hraje se jen v odpovědi na odstranění nebo před blokováním (`EngineProtection`).
                return nil
            case .tapHost, .attachSelf:
                // Jen spouštěné schopnosti aur a výbavy (aktivované „{1}: tap enchanted creature“ pilot nepoužívá).
                return nil
            case .copySelf:
                value = 50
            case .addColoredMana:
                // Rituály pilot zatím nesesílá (vyplatí se jen jako most k dalšímu kouzlu); spouštěče manu přidají samy.
                return nil
            case .digOnto(let dig):
                value = dig.types == .land ? 30 + 3 * Double(dig.count) : 45 + 3 * Double(dig.count)
            case .bolster(let count), .support(let count):
                guard !myCreatures.isEmpty else { break }
                value = 8 * Double(count)
            case .returnLand:
                // Jen spouštěč karoo země, nikdy z vlastní vůle.
                return nil
            case .untapSelf, .untapTarget, .dayNight:
                // Odklepnutí samo nic nedá: pilot ho neaktivuje, spouštěče odklepnou samy.
                return nil
            case .graveyardHate:
                // Má smysl jen proti bytostem na hřbitově (oživení, flashback bytostí, escape).
                guard opponents(of: seat).contains(where: { players[$0].graveyard.contains { cards[$0].isCreature } }) else { break }
                value = 8
            case .holdUntilNextTurn(let hold):
                let theirs = battlefield.filter { $0.controller != seat && $0.isCreature }
                guard !theirs.isEmpty else { break }
                if hold.toughness > 0, let id = bestKill(seat, filter: .creature, damage: hold.toughness, minimumThreat: Self.removalThreshold, toughnessOnly: true),
                   let target = battlefield.first(where: { $0.id == id }) {
                    value = 50 + threat(target)
                } else if hold.all {
                    value = 15 + Double(theirs.count * hold.power) * 3
                } else {
                    value = 20 + Double(hold.pacify ? 10 : hold.power * 2)
                }
            case .cantBlock:
                let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped && !$0.cantBlock }.count
                let attackers = myCreatures.filter { $0.canAct && !$0.tapped }.count
                guard blockers > 0, precombat, attackers > 0 else { break }
                value = 30
            case .tapDown(let count, let stun):
                // Klepnutí blokařů má smysl před útokem, se zamčením (stun) i jindy.
                let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped }.count
                let attackers = myCreatures.filter { $0.canAct && !$0.tapped }.count
                guard blockers > 0 else { break }
                value = (precombat && attackers > 0 ? 40 : 15) + Double(min(count, blockers)) * 3 + (stun ? 12 : 0)
            case .copySpell(let count, let own):
                // Jen když je co kopírovat (jinak třeba Reverberate v hlavní fázi nemá smysl).
                guard let position = copyableSpell(seat, own: own) else { return nil }
                let original = stack[position]
                let nested = original.effects.contains { if case .copySpell = $0 { true } else { false } }
                value = Double(count) * (nested ? 10 : score(original.effects, seat: seat, x: original.x, precombat: precombat) ?? 10)
            case .energy(let count):
                value = 6 * Double(max(0, amount(count)))
            case .namedCounters(let name, let count, let onTarget):
                if onTarget && myCreatures.isEmpty { return nil }
                value = (name == "shield" || Abilities.names.contains { $0.0 == name } ? 20 : 8) + 2 * Double(max(0, amount(count)))
            case .vote(let vote):
                let outcome = voteOutcome(seat, vote)
                let total = outcome.applied.reduce(0.0) { sum, pick in sum + Double(pick.times) * outcome.values[pick.option] }
                value = total > 0 ? total : nil
            case .emblem(_, let opponents):
                // Emblém nikdo neodstraní: trvalé zesílení (nebo trvalá škoda soupeřům).
                value = opponents ? 30 : 50
            case .dice(let sides, let rows):
                // Očekávaná hodnota: skóre řádků vážené podle toho, kolik čísel pokrývají.
                let total = rows.reduce(0.0) { sum, row in
                    let weight = Double(row.high - row.low + 1) / Double(max(1, sides))
                    return sum + weight * (score(row.effects, seat: seat, x: x, precombat: precombat) ?? 0)
                }
                value = total > 0 ? total : nil
            case .explore:
                value = 30
            case .connive(let count, _):
                value = 25 + 5 * Double(amount(count))
            case .conditional(let condition, let inner):
                // Podmínka se ověří až při vyhodnocení; AI počítá se stavem teď.
                value = allows(condition, seat: seat) ? score(inner, seat: seat, x: x, precombat: precombat) : nil
            case .hideaway:
                // Karta navíc na později (jako lízání jedné horší).
                value = 25
            case .playHidden:
                // Ohodnotí se v `useAbilities` podle ukryté karty.
                value = nil
            case .discover(let limit):
                // Kouzlo zdarma: zhruba hodnota karty dané manové hodnoty.
                value = 30 + 10 * Double(limit)
            case .prepare:
                // Kopie kouzla navíc (CR 723.3c).
                value = 25
            case .transform:
                // Otočení se vyplatí, když je druhá strana silnější (odhad podle síly a hodnoty karty).
                value = 30
            case .levelUp:
                // Cena úrovně se počítá v `growthBonus` podle toho, jak daleko je další pás.
                value = 0
            case .monstrosity(let count), .adapt(let count):
                // Bonus za „becomes monstrous“ a podmínky (už monstrózní, už má žetony) dořeší `chooseAbility`.
                let added = Double(max(0, amount(count)))
                guard added > 0 else { return nil }
                value = 14 + 6 * added
            case .voteExile:
                let threat = bestTargetThreat(seat, filter: PermFilter(types: .nonland), destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 50 + threat
            case .manifest(let count, _, _):
                value = 35 + 8 * Double(amount(count))
            case .impulse(let count, let window, _, let free):
                // Jako líznutí, jen slabší: co se nestihne zahrát, propadne.
                let exiled = Double(amount(count))
                guard exiled >= 1 else { break }
                value = free ? 60 + 6 * exiled : window == .thisTurn ? 35 + 2 * exiled : 45 + 3 * exiled
            case .newHand(let count, let optional):
                value = !optional || wantsNewHand(seat, draw: amount(count)) ? 50 + 2 * Double(amount(count)) : nil
            case .wheel(let count):
                // Wheel se vyplatí, když mám málo karet a soupeři hodně (nebo jen dost karet celkově).
                let mine = players[seat].hand.count - 1
                let theirs = opponents(of: seat).map { players[$0].hand.count }.max() ?? 0
                value = count - mine >= 3 ? 40 + 4 * Double(count - mine) - 2 * Double(max(0, count - theirs)) : nil
            case .partyCombat: break // Jde jen o spouštěnou schopnost a pilot ji nesesílá.
            case .gainLife: value = 8
            case .monarch: value = monarch == seat ? nil : 45
            case .loseLifeSelf(let count):
                if players[seat].life <= count + 5 { return nil }
                total -= 3
            case .discardSelf:
                total -= 3
            }
            if let value {
                total += value
                useful = true
            }
        }
        return useful ? total : nil
    }
}
