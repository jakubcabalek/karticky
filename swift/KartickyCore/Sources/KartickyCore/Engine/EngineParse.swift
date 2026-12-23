import Foundation

// Čtení Oracle textu karty do efektů enginu. Text se rozdělí na odstavce (jedna schopnost na řádek),
// u každého se pozná spouštěč („When ~ enters“, „Whenever ~ attacks“ …) a ve zbytku se hledají
// známé věty. Čemu engine nerozumí, to přeskočí a kartě sníží `support`.

/// Regulární výraz se skupinami (NSRegularExpression je po vytvoření bezpečný mezi vlákny).
final class Rx: @unchecked Sendable {
    let regex: NSRegularExpression

    init(_ pattern: String) {
        // Vzory jsou konstanty v tomhle souboru; chybný vzor je chyba programu.
        // swiftlint:disable:next force_try
        regex = try! NSRegularExpression(pattern: pattern)
    }

    /// Skupiny prvního výskytu (index 0 celý výskyt, chybějící skupina je „“).
    func first(_ text: String) -> [String]? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return groups(match, text)
    }

    func all(_ text: String) -> [[String]] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { groups($0, text) }
    }

    func replace(_ text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    func matches(_ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private func groups(_ match: NSTextCheckingResult, _ text: String) -> [String] {
        (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}

let numberWords: [String: Int] = [
    "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
    "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fifteen": 15, "twenty": 20,
]
let amountPattern = #"an|a|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fifteen|twenty|x|\d+"#

func amount(_ word: String) -> Amount {
    let trimmed = word.trimmingCharacters(in: .whitespaces)
    if trimmed == "x" { return .x }
    return .fixed(numberWords[trimmed] ?? Int(trimmed) ?? 1)
}

func number(_ word: String) -> Int {
    let trimmed = word.trimmingCharacters(in: .whitespaces)
    return numberWords[trimmed] ?? Int(trimmed) ?? 1
}

/// Efekty z jedné věty nebo odstavce (malými písmeny, jméno karty jako „~“).
func parseEffects(_ text: String) -> [Effect] {
    switch text {
    case "~ deals damage to target creature equal to the total number of instant and sorcery cards you own in exile and in your graveyard.":
        return [.damage(.count(.graveyard(creaturesOnly: false, spellsOnly: true, all: false)), .creature(PermFilter(types: .creature)))]
    case "you may tap or untap target permanent, then you may tap or untap another target permanent.", "tap or untap target permanent, then tap or untap another target permanent.":
        return [.tapDown(2, stun: false)]
    case "~ deals x damage divided as you choose among up to two target creatures and/or planeswalkers. if x is 6 or more, ~ deals twice x damage divided as you choose among them instead.":
        return [.damage(.x, .creature(PermFilter(types: [.creature, .planeswalker])))]
    default: break
    }
    if text == "choose odd or even. exile each creature with mana value of the chosen quality." { return [.exileByParity] }
    if text == "permanents you control gain hexproof and indestructible until end of turn." {
        // Heroic Intervention: pro boj a odstranění rozhodují bytosti.
        return [.pumpTeam(power: .fixed(0), toughness: .fixed(0), keywords: [.hexproof, .indestructible])]
    }
    if ["copy it. you may choose new targets for the copy.", "copy it. choose new targets for the copy.", "copy it."].contains(text) { return [.copySpell(1, own: true)] }
    if let themed = themeEffects(text) { return themed }
    if let protection = protectionEffects(text) { return protection }
    // Emblém (CR 114): text v uvozovkách patří emblému, ne této schopnosti.
    if text.contains("an emblem with"), let match = Patterns.emblem.first(text), let range = text.range(of: match[0]) {
        let rest = text.replacingCharacters(in: range, with: "").trimmingCharacters(in: .whitespaces)
        let abilities = match[2].components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        let body = abilities.joined(separator: "\n").replacingOccurrences(of: "this emblem", with: "~")
        var effects = rest.isEmpty ? [] : parseEffects(rest)
        if EngineCard.emblem(body) != nil { effects.append(.emblem(body, opponents: match[1].contains("opponent"))) }
        return effects
    }
    // „You may pay {2}. If you do, …“: platba je volitelná, efekty až po ní.
    // „Create two 1/1 … tokens. They gain haste. Sacrifice them at the beginning of the next end step.“
    if let match = Patterns.temporaryTokens.first(text) {
        let haste: Abilities = match[2].isEmpty ? [] : .haste
        let created = parseEffects(match[1] + ".").map { effect -> Effect in
            guard case .tokens(let amount, let power, let toughness, let keywords, let subtype) = effect else { return effect }
            return .tokens(amount, power: power, toughness: toughness, keywords: keywords.union(haste), subtype: subtype)
        }
        guard created.contains(where: { if case .tokens = $0 { true } else { false } }) else { return [] }
        return created + [.sacrificeNewTokensAtEnd]
    }
    if let match = Patterns.payThen.first(text) {
        let inner = parseEffects(match[2])
        return inner.isEmpty ? [] : [.payThen(EngineCost(match[1]), inner)]
    }
    if let match = Patterns.flicker.first(text) {
        var flicker = Flicker(delayed: !match[7].isEmpty, tapped: !match[4].isEmpty, counter: !match[6].isEmpty, yourControl: match[5] == "your")
        if match[1] != "~" && match[1] != "it" {
            let what = match[3].replacingOccurrences(of: "you control", with: "").trimmingCharacters(in: .whitespaces)
            guard let filter = permFilter(what) else { return [] }
            flicker.filter = filter
            flicker.own = match[3].contains("you control")
            flicker.count = match[1].contains("up to two") ? 2 : 1
        }
        return [.flicker(flicker)]
    }
    let selfOnly = text.components(separatedBy: ", ").last ?? text
    if selfOnly == "sacrifice ~." || text == "sacrifice ~." { return [.sacrificeSelf] }
    if selfOnly == "return ~ to its owner's hand." || text == "return ~ to its owner's hand." { return [.bounceSelf] }
    // Házení mincí a tajné volby engine nehraje (Fiery Gambit, Prisoner's Dilemma).
    if text.contains("flip a coin") || text.contains("secretly chooses") { return [] }
    // „Metalcraft — if you control three or more artifacts, draw two cards.“: efekty jen, když podmínka platí.
    if !text.contains("instead"), !text.dropLast().contains(". "), let match = Patterns.conditional.first(text),
       let condition = activationCondition(match[1]) {
        let inner = parseEffects(match[2])
        if !inner.isEmpty { return [.conditional(condition, inner)] }
    }
    // „If seven or more creatures died this turn, instead …“: silnější varianta téhož efektu, ne efekt navíc.
    let sentences = text.components(separatedBy: ". ")
    let kept = sentences.filter { !($0.hasPrefix("if ") && $0.contains("instead")) }
    if kept.count < sentences.count && !kept.isEmpty {
        return readEffects(kept.joined(separator: ". "))
    }
    return readEffects(text)
}

private func readEffects(_ text: String) -> [Effect] {
    var effects: [Effect] = []
    // Angel of Serenity: „creatures from the battlefield and/or creature cards from graveyards“ = bytosti na bojišti.
    let text = text.replacingOccurrences(of: "creatures from the battlefield and/or creature cards from graveyards", with: "creatures")
        // „Non-Angel, non-Demon creature“: výčet výjimek drží pohromadě (čárka by jinak ukončila cíl).
        .replacingOccurrences(of: ", non-", with: " non-")
    // Rozděleno na menší funkce kvůli velikosti rámce zásobníku v Debug buildu (viz `read`).
    if let result = readEffectsStage1(text, &effects) { return result }
    if let result = readEffectsStage2(text, &effects) { return result }
    if let result = readEffectsStage3(text, &effects) { return result }
    if let result = readEffectsStage4(text, &effects) { return result }
    if let result = readEffectsStage5(text, &effects) { return result }
    return readEffectsStage6(text, &effects)
}

@inline(never)
private func readEffectsStage1(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    // Hlasování (CR 701.38): celá věta je jedna akce, části se nečtou zvlášť.
    if text.contains("votes for"), let vote = readVote(text) { return [vote] }

    if text.contains("destroy") || text.contains("exile") {
        if let match = Patterns.destroyAll.first(text) {
            // „Destroy all creatures, then …“: jen část před čárkou.
            let what = match[2].components(separatedBy: ", then")[0]
            // Volené, hlasované nebo podmíněné hromadné ničení (Council's Judgment, Steel Hellkite, Blast Zone) není wipe.
            let chosen = ["chosen", "votes", "unless", "dealt", "controlled by", "equal to", "mana value x"].contains { what.contains($0) }
            if !what.contains("card"), !what.contains("spell"), !mine(what), !chosen, let filter = permFilter(what),
               !(what.contains("mana value") && filter.maxValue == nil) {
                effects.append(.destroyAll(filter, exile: match[1] == "exile", oneSided: oneSided(what)))
            }
        }
        for match in Patterns.destroyTarget.all(text) {
            var what = match[3]
            // „Exile target … until ~ leaves the battlefield“ (Banishing Light, CR 610.3).
            let untilLeaves = match[1] == "exile" && what.hasSuffix(" until ~ leaves the battlefield")
            if untilLeaves { what = String(what.dropLast(" until ~ leaves the battlefield".count)) }
            guard !what.contains("card"), !what.contains("spell"), !mine(what), let filter = permFilter(what) else { continue }
            let count = match[2].isEmpty ? 1 : number(match[2].replacingOccurrences(of: "up to ", with: ""))
            if untilLeaves {
                if count == 1 { effects.append(.exileUntilLeaves(filter)) }
                continue
            }
            // „Exile target creature you control, then return it“ (flicker) není odstranění.
            if match[1] == "exile" && text.contains("return") && (text.contains("to the battlefield") || text.contains("under")) {
                continue
            }
            effects.append(.destroy(filter, exile: match[1] == "exile", count: count))
        }
    }
    if text.contains("owner's library") || text.contains("the owner of target") {
        if let match = Patterns.tuck.first(text) ?? Patterns.ownerTucks.first(text),
           !match[1].contains("card"), !mine(match[1]), let filter = permFilter(match[1]) {
            effects.append(.destroy(filter, exile: true, count: 1))
        }
    }
    if text.contains("damage") {
        if let match = Patterns.bite.first(text), match[1].contains("creature") || match[1].contains("permanent") {
            effects.append(.bite(fight: false))
        }
        for match in Patterns.damage.all(text) {
            let value = amount(match[1])
            // „…, where X is …“ je výpočet X (počítá se jinde), ne část cíle.
            let whom = match[2].components(separatedBy: ", where ")[0]
            if whom.hasPrefix("any target") || whom.contains("targets") || whom.contains("any number of") {
                effects.append(.damage(value, .any))
            } else if whom.hasPrefix("each opponent") || whom.hasPrefix("each player") || whom.hasPrefix("each other player") {
                effects.append(.damageOpponents(value))
            } else if whom.hasPrefix("each creature") || whom.hasPrefix("each other creature") || whom.hasPrefix("each attacking creature") {
                guard let filter = permFilter(whom.components(separatedBy: " and each ")[0]) else { continue }
                effects.append(.damageAllCreatures(value, filter, oneSided: oneSided(whom)))
                if whom.contains("each player") || whom.contains("each opponent") { effects.append(.damageOpponents(value)) }
            } else if whom.contains("target creature") || whom.contains("creature or planeswalker") || whom.contains("target attacking")
                        || whom.contains("target blocking") || (whom.contains("target") && whom.contains("creature")) {
                // „Target creature you control“ (na vlastní bytost) engine nehraje: věta se nečte.
                guard !mine(whom), let filter = permFilter(whom) else { continue }
                effects.append(.damage(value, .creature(filter)))
            } else if whom.hasPrefix("target player") || whom.hasPrefix("target opponent") || whom.hasPrefix("that player")
                        || whom.hasPrefix("target player or planeswalker") {
                effects.append(.damage(value, .player))
            }
        }
        effects.removeAll { $0 == .draw(.fixed(0)) }
    }
    if containsWord(text, "fights") || containsWord(text, "fight") {
        effects.append(.bite(fight: true))
    }
    return nil
}

@inline(never)
private func readEffectsStage2(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    if text.contains("until end of turn") {
        // Bile Blight: „target creature and all other creatures with the same name“ je cílené, ne plošné.
        var statText = text.replacingOccurrences(of: "target creature and all other creatures with the same name as that creature", with: "target creature")
        if text.hasPrefix("until end of turn, ") {
            // „Until end of turn, creatures you control get +1/+1 and creatures your opponents control get -1/-1“:
            // každá část zvlášť ve tvaru „… get +A/+B until end of turn“.
            let body = text.dropFirst("until end of turn, ".count).components(separatedBy: ".")[0]
            statText = body.components(separatedBy: " and creatures").enumerated().map { index, clause in
                (index == 0 ? "" : "creatures") + clause.components(separatedBy: ", where")[0] + " until end of turn"
            }.joined(separator: ". ")
        }
        let stats = Patterns.teamStat.all(statText)
        for match in stats {
            let whose = match[1]
            let grant = Abilities.parse(match[6])
            if match[2] == "-" || match[4] == "-" {
                let oneSided = whose.contains("opponents") || whose.contains("don't") || whose.contains("aren't")
                effects.append(.weakenAll(amount(match[5]), oneSided: oneSided))
            } else if whose.contains("you control") {
                effects.append(.pumpTeam(power: amount(match[3]), toughness: amount(match[5]), keywords: grant))
            }
        }
        if stats.isEmpty, let match = Patterns.targetStat.first(text) {
            if match[3] == "-" {
                effects.append(.weaken(amount(match[4])))
            } else if match[1] == "+" {
                // „Gets +X/+X …, where X is the number of creatures you control“ (Bast): X podle počtu bytostí.
                let perCreature = text.contains("where x is the number of creatures you control")
                func scaled(_ value: Amount) -> Amount { perCreature && value == .x ? .perCreature : value }
                effects.append(.pump(power: scaled(amount(match[2])), toughness: scaled(amount(match[4])), keywords: Abilities.parse(match[5])))
            }
        } else if let match = Patterns.teamGains.first(text), !Abilities.parse(match[1]).isEmpty {
            effects.append(.pumpTeam(power: .fixed(0), toughness: .fixed(0), keywords: Abilities.parse(match[1])))
        } else if let match = Patterns.targetGains.first(text), !Abilities.parse(match[1]).isEmpty {
            effects.append(.pump(power: .fixed(0), toughness: .fixed(0), keywords: Abilities.parse(match[1])))
        }
    }
    if let match = Patterns.selfPump.first(text) {
        func signed(_ text: String) -> Amount {
            let value = amount(String(text.dropFirst()))
            guard text.hasPrefix("-") else { return value }
            if case .fixed(let n) = value { return .fixed(-n) }
            return .fixed(0)
        }
        // „-X“ engine neumí: taková věta se nečte.
        if !(match[1] == "-x" || match[2] == "-x") {
            effects.append(.pumpSelf(power: signed(match[1]), toughness: signed(match[2]), keywords: Abilities.parse(match[3])))
        }
    } else if let match = Patterns.selfGains.first(text), !Abilities.parse(match[1]).isEmpty {
        effects.append(.pumpSelf(power: .fixed(0), toughness: .fixed(0), keywords: Abilities.parse(match[1])))
    } else if Patterns.selfUnblockable.matches(text) {
        effects.append(.pumpSelf(power: .fixed(0), toughness: .fixed(0), keywords: .unblockable))
    } else if Patterns.regenerateSelf.matches(text) {
        effects.append(.regenerateSelf)
    } else if text.hasPrefix("when ~ dies, put it on the bottom of its owner's library") {
        effects.append(.tuckSelf)
    }
    if text.contains("target creature can't be blocked this turn") || text.contains("target creature you control can't be blocked this turn") {
        effects.append(.pump(power: .fixed(0), toughness: .fixed(0), keywords: .unblockable))
    }
    if text.contains("of your library") && text.contains("into your hand") && !text.contains("search") && !text.contains("draw") {
        // „Look at the top N cards, put K of them into your hand“ jako líznutí K karet.
        if let match = Patterns.dig.first(text) {
            effects.append(.draw(.fixed(number(match[1]))))
        } else if text.contains("pile into your hand") {
            effects.append(.draw(.fixed(3)))
        } else if text.contains("top") {
            effects.append(.draw(.fixed(1)))
        }
    }
    if text.contains("owner's hand") || text.contains("owners' hand") {
        let text = text.replacingOccurrences(of: "owners' hand", with: "owner's hand")
        for match in Patterns.bounce.all(text) where !match[2].contains("card") && !mine(match[2]) {
            guard let filter = permFilter(match[2]) else { continue }
            let count = match[1].isEmpty ? 1 : number(match[1].replacingOccurrences(of: "up to ", with: ""))
            for _ in 0..<min(count, 6) { effects.append(.bounce(filter)) }
        }
        if let match = Patterns.bounceAll.first(text), !match[1].contains("card"), !mine(match[1]), let filter = permFilter(match[1]) {
            effects.append(.bounceAll(filter, oneSided: oneSided(match[1])))
        }
    }
    if text.contains("sacrifices"), let match = Patterns.edict.first(text), match[3].contains("creature") {
        effects.append(.edict(number(match[2])))
    }
    if text.contains("gain control of"), text.contains("target"), !text.contains("until end of turn"),
       let match = Patterns.steal.first(text), let filter = permFilter(match[1]) {
        effects.append(.steal(filter))
    }
    return nil
}

@inline(never)
private func readEffectsStage3(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    // „Discard your hand. If you do, draw four cards“ (Sauron) a „discard your hand, then draw …“: nová ruka.
    let wheelWords = ["each player discards their hand", "each player may discard their hand", "each player shuffles their hand"]
    if wheelWords.contains(where: text.contains), let match = Patterns.wheelDraw.first(text) {
        effects.append(.wheel(number(match[1])))
        return effects
    }
    let newHand = text.contains("discard your hand") ? Patterns.draw.first(text) : nil
    if let newHand {
        effects.append(.newHand(amount(newHand[2]), optional: text.contains("if you do")))
    }
    if text.contains("draw"), newHand == nil, let match = Patterns.sharedDraw.first(text) {
        // „You and target opponent each draw three cards“: líznu já i jeden soupeř (karty pro soupeře AI bere jako cenu).
        let value: Amount = match[1] == "that many" ? .fixed(2) : amount(match[1])
        effects.append(.draw(value))
        effects.append(.opponentDraws(value))
    } else if text.contains("draw"), newHand == nil {
        for match in Patterns.draw.all(text) {
            var value: Amount = match[2] == "that many" ? .fixed(2) : amount(match[2])
            if text.contains("card for each creature you control") { value = .perCreature }
            switch match[1] {
            case "", "you ", "target player ": effects.append(.draw(value))
            case "each player ": effects.append(.eachPlayerDraws(value))
            default: break
            }
        }
        if text.contains("draw cards equal to") || text.contains("draws cards equal to") { effects.append(.draw(.fixed(2))) }
    }
    if text.contains("discard") {
        if let match = Patterns.opponentsDiscard.first(text) {
            effects.append(.opponentsDiscard(match[1] == "their hand" ? 7 : number(match[1])))
        } else if let match = Patterns.selfDiscard.first(text) {
            effects.append(.discardSelf(number(match[1])))
        }
    }
    if text.contains("life") {
        if let match = Patterns.opponentsLose.first(text) { effects.append(.loseLifeOpponents(amount(match[1]))) }
        if let match = Patterns.targetLoses.first(text) { effects.append(.loseLifeTarget(amount(match[1]))) }
        if let match = Patterns.gain.first(text) {
            effects.append(.gainLife(amount(match[1])))
        } else if text.contains("you gain life equal to") || text.contains("you gain that much life") {
            effects.append(.gainLife(.fixed(3)))
        }
        if let match = Patterns.selfLoses.first(text) { effects.append(.loseLifeSelf(number(match[1]))) }
    }
    return nil
}

@inline(never)
private func readEffectsStage4(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    if text.contains("token") {
        let perOpponent = text.contains("tokens equal to the number of opponents you have")
        let tokenText = perOpponent ? text.replacingOccurrences(of: "create a number of ", with: "create a ") : text
        for match in Patterns.tokens.all(tokenText) {
            let words = match[4].split(separator: " ").map(String.init).filter { !colorWords.contains($0) }
            var count = amount(match[1])
            if text.contains("for each creature you control") { count = .perCreature }
            if perOpponent { count = .opponents }
            effects.append(.tokens(
                count, power: Int(match[2]) ?? 1, toughness: Int(match[3]) ?? 1,
                keywords: Abilities.parse(match[5]), subtype: words.joined(separator: " ")
            ))
        }
        if let match = Patterns.treasure.first(text) { effects.append(.treasure(amount(match[1]))) }
        for match in Patterns.artifactToken.all(text) {
            effects.append(.artifactToken(amount(match[1]), ArtifactToken(rawValue: match[2])!))
        }
    }
    if text.contains("search your library for") {
        if let match = Patterns.searchLand.first(text) {
            let count = match[2].isEmpty ? 1 : number(match[2])
            if text.contains("onto the battlefield") {
                if text.contains("the other into your hand") || text.contains("the other in your hand") {
                    effects.append(.rampLand(count: 1, tapped: text.contains("tapped")))
                    effects.append(.landToHand(1))
                } else {
                    effects.append(.rampLand(count: min(count, 3), tapped: text.contains("tapped")))
                }
            } else if text.contains("your hand") {
                effects.append(.landToHand(min(count, 3)))
            }
        } else if let match = Patterns.search.first(text) {
            if text.contains("onto the battlefield") {
                effects.append(.tutor(cardTypes(match[1]), toBattlefield: true))
            } else if text.contains("into your hand") || text.contains("on top") {
                effects.append(.tutor(cardTypes(match[1]), toBattlefield: false))
            }
        }
    }
    if text.contains("from your hand onto the battlefield"), let match = Patterns.landFromHand.first(text) {
        effects.append(.landFromHand(match[2].isEmpty ? 1 : number(match[2])))
    }
    if text.contains("play an additional land this turn") || text.contains("play two additional lands this turn") {
        effects.append(.landFromHand(text.contains("two additional") ? 2 : 1))
    }
    if text.contains("-1/-1 counter"), let match = Patterns.minusCounters.first(text) {
        if match[2].hasPrefix("each") {
            effects.append(.weakenAll(amount(match[1]), oneSided: oneSided(match[2])))
        } else if !mine(match[2]) {
            effects.append(.weaken(amount(match[1])))
        }
    }
    if text.contains("deals damage equal to its power to any target") { effects.append(.damage(.fixed(3), .any)) }
    if text.contains("damage equal to the number of creatures you control to target creature") {
        effects.append(.damage(.perCreature, .creature(.creature)))
    }
    // Inquisition, Thoughtseize a spol.: soupeř přijde o jednu kartu.
    if text.contains("reveals their hand"), text.contains("discards that card") { effects.append(.opponentsDiscard(1)) }
    // Kopie kouzla (CR 707.10): „copy target instant or sorcery spell“, ve spouštěči při seslání „copy that spell“.
    if text.contains("copy"), let match = Patterns.copySpell.first(text) {
        effects.append(.copySpell(match[3].isEmpty ? 1 : 2, own: match[2] != " an opponent controls"))
    }
    // Pojmenované žetony: „put a quest counter on ~“, „put a shield counter on target creature“.
    if text.contains("counter"), let match = Patterns.namedPut.first(text), !["loyalty", "lore"].contains(match[2]),
       !text.contains("for each") {
        effects.append(.namedCounters(match[2], amount(match[1]), onTarget: match[3].hasPrefix("target")))
    }
    // Transform (CR 701.27): jen bezpodmínečná věta; „exile ~, then return … transformed“ zjednodušeně jako otočení.
    if text.contains("transform"), Patterns.transformSelf.matches(text) { effects.append(.transform) }
    // Prepare (CR 723.3a): jen bez podmínky „if …“, kterou engine u spouštěčů neověřuje.
    if text.contains("~ becomes prepared"), !text.contains(" if ") { effects.append(.prepare) }
    return nil
}

@inline(never)
private func readEffectsStage5(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    // Explore, connive, discover (CR 701.44, 701.50, 701.57).
    if text.contains("explores"), let match = Patterns.explore.first(text), !text.contains("whenever") {
        effects.append(.explore(onTarget: match[1].hasPrefix("target")))
    }
    if text.contains("connives"), let match = Patterns.connive.first(text), !text.contains("where x is") {
        effects.append(.connive(match[2].isEmpty ? .fixed(1) : amount(match[2]), onTarget: match[1].hasPrefix("target")))
    }
    if text.contains("discover"), let match = Patterns.discover.first(text) {
        effects.append(.discover(Int(match[1]) ?? 1))
    }
    // Monstrosity a adapt (CR 701.37, 701.46); „monstrosity X, where X is …“ bez {X} v nákladu: odhad 3.
    if let match = Patterns.monstrosity.first(text) {
        let count: Amount = match[3].isEmpty ? amount(match[2]) : .fixed(3)
        effects.append(match[1] == "adapt" ? .adapt(count) : .monstrosity(count))
    }
    // Energie (CR 107.14): „you get {e}{e}“, „you get six {e}“.
    if text.contains("{e}"), let match = Patterns.energyGain.first(text) {
        effects.append(.energy(match[1].isEmpty ? amount(match[2]) : .fixed(match[1].components(separatedBy: "{e}").count - 1)))
    }
    // Manifest, manifest dread, cloak (CR 701.40, 701.62, 701.58).
    if text.contains("manifest") || text.contains("cloak"), let match = Patterns.manifest.first(text),
       !text.contains("manifest a card from your hand"), !text.contains("number of") {
        let count: Amount = !match[3].isEmpty ? .fixed(2) : match[2].isEmpty ? .fixed(1) : amount(match[2])
        effects.append(.manifest(count, dread: match[1] == "manifest dread", cloak: match[1].hasPrefix("cloak")))
    }
    // Impulse (CR 601.3, 305.2): „exile the top N cards of your library. [until …,] you may play those cards [this turn]“.
    // „You may “ je z textu už pryč.
    if text.contains("of your library"), text.contains("play") || text.contains("cast"),
       let match = Patterns.impulse.first(text) {
        // „Where X is …“ (Dragonhawk, Worf) není X z nákladu: odhad 2.
        let count: Amount = match[1].isEmpty ? .fixed(1) : match[1] == "x" && text.contains("where x is") ? .fixed(2) : amount(match[1])
        if text.contains("cast a ") || text.contains("cast an ") || text.contains("put a land card") || text.contains("one of them")
            || text.contains("mana value") || text.contains("if it's") {
            // Z odkrytých karet jde zahrát jen jedna nebo jen některé (Herald of Amity, Epic Experiment zjednodušeně).
            effects.append(.draw(.fixed(1)))
        } else {
            let window: ImpulseWindow
            if text.contains("next turn") || text.contains("next end step") {
                window = .nextTurn
            } else if text.contains("remains exiled") || text.contains("until you exile another") {
                window = .whileExiled
            } else {
                window = .thisTurn
            }
            let spellsOnly = !text.contains("play")
            effects.append(.impulse(count, window, spellsOnly: spellsOnly, free: text.contains("without paying")))
        }
    }
    if text.contains("+1/+1 counter") {
        for match in Patterns.plusCounters.all(text) {
            let target: CounterTarget
            switch match[2] {
            case "~", "it", "that creature": target = .own
            case let whom where whom.hasPrefix("each ") && whom.hasSuffix("creature you control"): target = .team
            case let whom where whom.hasPrefix("each ") && whom.hasSuffix(" you control"):
                // „Each Wraith you control“: jen bytosti toho typu.
                let word = whom.replacingOccurrences(of: "each ", with: "").replacingOccurrences(of: "other ", with: "")
                    .replacingOccurrences(of: " you control", with: "")
                target = ["permanent", "artifact", "land"].contains(word) ? .team : .tribe(word)
            default: target = .target
            }
            effects.append(.counters(amount(match[1]), target))
        }
    }
    if text.contains("proliferate") { effects.append(.proliferate) }
    return nil
}

@inline(never)
private func readEffectsStage6(_ text: String, _ effects: inout [Effect]) -> [Effect] {
    if text.contains("graveyard") {
        if text.contains("sacrifices all creatures they control, then puts all cards they exiled this way onto the battlefield") {
            effects.append(.livingDeath)
        } else if text.contains("choose two target creature cards in your graveyard") && text.contains("return the chosen cards to the battlefield") {
            // Victimize: obětování jedné bytosti engine nepočítá.
            effects += [.raise(.creature, toBattlefield: true, anyGraveyard: false), .raise(.creature, toBattlefield: true, anyGraveyard: false)]
        } else if let match = Patterns.raise.first(text) {
            // Jen omezení, která výběr ověří (`graveyardFilter`); jinak se věta nečte.
            // Návrat „… tapped“ engine nerozliší (karta by přišla odklepnutá): taková věta se nečte.
            // „When ~ dies, return another target …“: karta sama už leží ve hřbitově a engine ji při výběru nerozliší.
            let another = text.contains("another target") && text.contains("dies")
            if let (types, filter) = graveyardFilter(match[1], with: match[2]), match[5].isEmpty, !another {
                effects.append(.raise(types, toBattlefield: match[4] == "the battlefield", anyGraveyard: match[3] != "your", filter: filter))
            }
        } else if let match = Patterns.reanimate.first(text) {
            if let (types, filter) = graveyardFilter(match[1], with: match[2]), match[4].isEmpty {
                effects.append(.raise(types, toBattlefield: true, anyGraveyard: match[3] != "your", filter: filter))
            }
        } else if text.contains("return all creature cards from your graveyard to the battlefield") {
            effects.append(.massReanimate)
        }
    }
    if text.contains("mill"), let match = Patterns.mill.first(text) {
        let amount: Amount = match[2] == "x" ? .x : .fixed(numberWords[match[2]] ?? Int(match[2]) ?? 3)
        effects.append(match[1] == "each player" ? .millEach(amount) : .mill(amount))
    } else if text.contains("mill"), let match = Patterns.millSelf.first(text) {
        effects.append(.millSelf(match[1] == "x" ? .x : .fixed(numberWords[match[1]] ?? Int(match[1]) ?? 1)))
    }
    if text.contains("investigate"), let match = Patterns.investigate.first(text) {
        effects.append(.artifactToken(.fixed(match[1] == "twice" ? 2 : match[1] == "three times" ? 3 : 1), .clue))
    }
    for match in Patterns.scry.all(text) {
        let count = Int(match[2]) ?? 1
        effects.append(match[1] == "scry" ? .scry(count) : .surveil(count))
    }
    if text.contains("exile all graveyards") { effects.append(.exileGraveyards(all: true)) }
    else if text.contains("exile target player's graveyard") || text.contains("exile target opponent's graveyard") {
        effects.append(.exileGraveyards(all: false))
    }
    if text.contains("extra turn after this one") { effects.append(.extraTurn) }
    if text.contains("you become the monarch") { effects.append(.monarch) }
    if text.contains("tap "), !text.contains("untap target"), let match = Patterns.tapTarget.first(text) {
        // „Tap target creature an opponent controls. It doesn't untap during its controller's next untap step.“
        let count = match[2] == "x" ? 2 : match[1].isEmpty ? (text.contains("target creatures") ? 2 : 1) : number(match[1])
        let stun = text.contains("doesn't untap") || text.contains("don't untap") || text.contains("stun counter")
        effects.append(.tapDown(count, stun: stun))
    } else if text.contains("tap all creatures your opponents control") || text.contains("tap all creatures target player controls") {
        effects.append(.tapDown(20, stun: text.contains("stun counter") || text.contains("don't untap")))
    }
    if text.contains("goad") {
        if text.contains("goad all creatures") || text.contains("goad each creature") || text.contains("creatures target player controls") && text.contains("goad") {
            effects.append(.goad(20))
        } else if let match = Patterns.goad.first(text) {
            effects.append(.goad(match[1].isEmpty ? 1 : number(match[1])))
        }
    }
    if text.contains("cop"), let match = Patterns.copyToken.first(text) {
        let count = match[1] == "x" ? 2 : number(match[1] == "a" ? "1" : match[1])
        effects.append(.copyToken(count, own: !match[3].isEmpty, nonland: match[2].contains("permanent")))
    }
    if text.contains("amass"), let match = Patterns.amass.first(text) {
        // „Amass Orcs 2“; starší karty „amass 2“ dělají armádu zombií.
        let kind = match[1].isEmpty || numberWords[match[1]] != nil ? "zombies" : match[1]
        effects.append(.amass(amount(match[2]), subtype: kind.hasSuffix("s") ? String(kind.dropLast()) : kind))
    }
    // „Add four mana in any combination of colors“ ve spouštěči: mana do zásoby (ne „for each counter removed“).
    if text.contains("mana"), let match = Patterns.addMana.first(text) { effects.append(.addMana(amount(match[1]))) }
    queueEffects(text, &effects)
    // Jen jako efekt, ne v hlavičce spouštěče „Whenever the Ring tempts you, …“ (jinak by se svádění zacyklilo).
    if text.replacingOccurrences(of: "whenever the ring tempts you", with: "").contains("the ring tempts you") {
        effects.append(.ringTempts)
    }
    return effects
}

extension Rx {
    /// Text bez výskytů vzoru (připomínky v závorkách).
    func regex(_ text: String) -> String {
        var result = text
        while let match = first(result), !match[0].isEmpty, let range = result.range(of: match[0]) {
            result.removeSubrange(range)
        }
        return result
    }
}

extension Set where Element == String {
    /// Seznam se smí opakovat (literál množiny s duplicitou by spadl).
    init(arrayLiteralWithDuplicates items: [String]) {
        self.init(items)
    }
}
