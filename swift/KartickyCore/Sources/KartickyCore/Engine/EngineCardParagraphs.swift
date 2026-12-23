import Foundation

// Čtení jednoho odstavce karty, kroky 1–4. Kroky jdou po sobě a první, který větu pozná, ji zpracuje.

extension EngineCard {
    @inline(never)
    mutating func readStage1(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Hideaway N (CR 702.75a): spouštěč při příchodu.
        if let match = Patterns.hideaway.first(paragraph) {
            triggers[.etb, default: []].append(.hideaway(Int(match[1]) ?? 4))
            return true
        }
        if paragraph == "if an opponent would draw a card except the first one they draw in each of their draw steps, instead that player skips that draw and you draw a card." {
            stealsDraws = true
            return true
        }
        if readReplacement(paragraph) { return true }
        if readCombatRule(paragraph) { return true }
        if paragraph == "~ can't be countered." {
            uncounterable = true
            return true
        }
        if let match = Patterns.altCost.first(paragraph) {
            var text = match[2].replacingOccurrences(of: " and ", with: ", ")
            if text.hasPrefix("pay {") { text = String(text.dropFirst(4)) }
            var extra: [ExtraCost] = []
            var parts: [String] = []
            for part in text.components(separatedBy: ", ") {
                if let exile = Patterns.exileFromHand.first(part) {
                    let colors: [String: ManaMask] = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
                    extra.append(.exileFromHand(colors[exile[2]]!, count: number(exile[1])))
                } else {
                    parts.append(part)
                }
            }
            if !parts.isEmpty {
                guard let cost = activationCost(parts.joined(separator: ", ")), !cost.tap, !cost.sacrifice, !cost.extra.contains(.exileSelf) else { return false }
                extra = cost.extra + extra
                altCost = AltCost(cost: cost.cost, extra: extra, notYourTurn: !match[1].isEmpty)
            } else {
                altCost = AltCost(extra: extra, notYourTurn: !match[1].isEmpty)
            }
            return true
        }
        switch paragraph {
        case "if ~ is in your opening hand, you may begin the game with it on the battlefield.": leyline = true; return true
        case "~ doesn't untap during your untap step.": noUntap = true; return true
        case "~ can block only creatures with flying.": blocksOnlyFlyers = true; return true
        default: break
        }
        if paragraph == "~ attacks each combat if able." {
            mustAttack = true
            return true
        }
        if paragraph == "untap ~ during each other player's untap step." {
            untapsEachUntap = true
            return true
        }
        if paragraph == "you have no maximum hand size." {
            noMaxHandSize = true
            return true
        }
        if let match = Patterns.graveyardGrant.first(paragraph), !Abilities.parse(match[2]).isEmpty {
            graveyardGrant = GraveyardGrant(keywords: Abilities.parse(match[2]), needsLand: match[1].isEmpty ? nil : match[1])
            return true
        }
        if let match = Patterns.graveyardEnterCounter.first(paragraph) {
            graveyardEnterCounter = match[1]
            return true
        }
        if let match = Patterns.additionalCost.first(paragraph) {
            if match[1].hasPrefix("you may ") { return true }
            guard let cost = activationCost(match[1]), cost.cost.total == 0, !cost.tap, !cost.sacrifice, !cost.extra.contains(.exileSelf)
            else { return false }
            castExtra = cost.extra
            return true
        }
        return nil
    }

    @inline(never)
    mutating func readStage2(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Tabulka hodu kostkou (CR 706.2): „When ~ enters, roll a d20.“ a řádky „1—9 | …“.
        if !bullets.isEmpty, let die = Patterns.rollDie.first(text), bullets.allSatisfy(Patterns.diceRow.matches) {
            var rows: [DiceRow] = []
            for bullet in bullets {
                guard let row = Patterns.diceRow.first(bullet) else { continue }
                let low = Int(row[1]) ?? 1
                rows.append(DiceRow(low: low, high: row[2].isEmpty ? low : Int(row[2]) ?? low,
                                    effects: parseEffects(row[3].replacingOccurrences(of: "you may ", with: ""))))
            }
            let effect = Effect.dice(sides: Int(die[1]) ?? 20, rows: rows)
            var head = text
            if let dash = head.range(of: " — "), head[..<dash.lowerBound].split(separator: " ").count <= 4 {
                head = String(head[dash.upperBound...])
            }
            let understood = rows.allSatisfy { !$0.effects.isEmpty }
            if types.contains(.instant) || types.contains(.sorcery) {
                modes = [[effect]]
                return understood
            }
            guard head.hasPrefix("when") || head.hasPrefix("at ") else { return false }
            return store(trigger: head, effects: [effect]) && understood
        }
        // Slovo schopnosti před modálním spouštěčem („Landfall — Whenever a land …, choose one —“).
        if !bullets.isEmpty, let dash = text.range(of: " — "), text[..<dash.lowerBound].split(separator: " ").count <= 3,
           text[dash.upperBound...].hasPrefix("when") || text[dash.upperBound...].hasPrefix("at ") {
            text = String(text[dash.upperBound...])
        }
        // „As ~ enters, choose Brotherhood or Enclave“ + odrážky: engine zvolí první možnost, které rozumí.
        if !bullets.isEmpty, text.hasPrefix("as ~ enters, choose") {
            for bullet in bullets {
                let body = bullet.range(of: " — ").map { String(bullet[$0.upperBound...]) } ?? bullet
                if read(body, bullets: []) { return true }
            }
            return false
        }
        if !bullets.isEmpty {
            // Hlavička režimů: u kouzla se režimy drží zvlášť, u spouštěče se vezme první, kterému engine rozumí.
            let parsed = bullets.map(parseEffects).filter { !$0.isEmpty }
            if types.contains(.instant) || types.contains(.sorcery) {
                modes += parsed
                if bullets.contains(where: { $0.contains("counter target") }) { readCounter(bullets.joined(separator: " ")) }
                return !parsed.isEmpty
            }
            // Aktivovaná modální schopnost („{1}{g}, {t}: choose one —“): každá aktivace volí jeden režim (CR 700.2),
            // takže jde o samostatné schopnosti se stejnou cenou. Režimy, kterým engine nerozumí, pilot nezvolí.
            if text.hasSuffix(": choose one —"), let colon = text.range(of: ": ", options: .backwards),
               !text.hasPrefix("when"), !text.hasPrefix("at "), let cost = activationCost(String(text[..<colon.lowerBound])) {
                guard !parsed.isEmpty else { return false }
                for effects in parsed {
                    var ability = cost
                    ability.effects = effects
                    activated.append(ability)
                }
                return true
            }
            guard let chosen = parsed.first else { return false }
            return store(trigger: text, effects: chosen)
        }
        if let match = Patterns.chapter.first(text) {
            let effects = parseEffects(match[2].replacingOccurrences(of: "you may ", with: ""))
            for _ in match[1].split(separator: ",") { chapters.append(effects) }
            return !effects.isEmpty || isHarmless(match[2])
        }
        // Channel (CR 207.2c): schopnost karty v ruce, náklad obsahuje „discard ~“; „it“ v efektu je ta karta.
        if text.hasPrefix("channel — "), let colon = text.range(of: ": ") {
            let costText = text[text.index(text.startIndex, offsetBy: "channel — ".count)..<colon.lowerBound]
                .replacingOccurrences(of: ", discard ~", with: "").replacingOccurrences(of: "discard ~", with: "")
            var body = String(text[colon.upperBound...]).replacingOccurrences(of: "you may ", with: "")
            if body.hasPrefix("it deals") { body = "~" + body.dropFirst(2) }
            let effects = parseEffects(body)
            guard !effects.isEmpty, var ability = costText.isEmpty ? Activated(effects: []) : activationCost(costText),
                  !ability.tap, !ability.sacrifice else { return false }
            ability.effects = effects
            channel.append(ability)
            return true
        }
        // Slova schopností („Landfall — …“, „Magecraft — …“) jsou jen nadpis.
        if let dash = text.range(of: " — "),
           text[..<dash.lowerBound].split(separator: " ").count <= 3 || text[..<dash.lowerBound].contains("council"),
           !text.hasPrefix("equip"), !text.hasPrefix("choose") {
            text = String(text[dash.upperBound...])
        }
        text = text.replacingOccurrences(of: "you may ", with: "")
        // Monstrosity: spouštěč při zmonstróznění, „enters or becomes monstrous“ i statická schopnost.
        for (prefix, enters) in [("when ~ becomes monstrous, ", false), ("when ~ enters or becomes monstrous, ", true)]
        where text.hasPrefix(prefix) {
            let effects = parseEffects(String(text.dropFirst(prefix.count)))
            guard !effects.isEmpty else { return false }
            triggers[.becomesMonstrous, default: []] += effects
            if enters { triggers[.etb, default: []] += effects }
            return true
        }
        if let match = Patterns.levelUp.first(text) {
            activated.append(Activated(cost: EngineCost(match[1]), effects: [.levelUp]))
            return true
        }
        return nil
    }

    @inline(never)
    mutating func readStage3(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        if let match = Patterns.becomesLevel.first(text) {
            let effects = parseEffects(match[2])
            guard !effects.isEmpty else { return false }
            levelTriggers[Int(match[1]) ?? 2, default: []] += effects
            return true
        }
        if text.hasPrefix("as long as ~ is monstrous, it has ") {
            monstrousKeywords = Abilities.parse(String(text.dropFirst("as long as ~ is monstrous, it has ".count)))
            return !monstrousKeywords.isEmpty
        }
        if let ability = readGraveyardAbility(text) {
            graveyardAbilities.append(ability)
            return true
        }
        if text.hasPrefix("while voting, vote an additional time") {
            extraVote = true
            return true
        }
        if text == "as ~ enters, choose a creature type." { choosesCreatureType = true }
        if text.hasPrefix("~ enters tapped") || text.hasPrefix("as ~ enters") || text.hasPrefix("~ can't be blocked")
            || text.hasPrefix("~ can't block") {
            return true
        }

        if let match = Patterns.equip.first(text) {
            if attach == nil { attach = Attach() }
            attach?.equip = EngineCost(match[1])
            return true
        }
        if text == "~ costs {1} less to cast for each attacking creature you control." {
            // Embercleave: sleva podle útočníků, mimo boj žádná (CR 601.2f).
            selfReduction = .counted(.attackingCreatures)
            return true
        }
        if text.contains("less to cast for each") {
            // Blasphemous Act a spol.: sleva podle stolu, zjednodušeně o čtyři.
            cost.generic = max(0, cost.generic - 4)
            return true
        }
        let reductionText = text.replacingOccurrences(of: " you cast of the chosen type cost ", with: " you cast cost ")
        if let match = Patterns.costReduction.first(reductionText), let reduction = costReduction(match[1], notFromHand: !match[2].isEmpty) {
            var reduction = reduction
            reduction.amount = Int(match[3]) ?? 1
            costReductions.append(reduction)
            return true
        }
        if text.hasPrefix("if you would gain life, you gain") {
            if text.contains("plus 1") { lifeBonus += 1 }
            if text.contains("twice that much") { lifeDoubler = true }
            return lifeBonus > 0 || lifeDoubler
        }
        if let match = Patterns.clone.first(text) {
            switch match[1] {
            case "a creature an opponent controls": clone = .opponentCreature
            case "a creature you control": clone = .ownCreature
            case "any artifact or creature": clone = .artifactOrCreature
            case "any artifact": clone = .artifact
            default: clone = .creature
            }
            return true
        }
        if let match = Patterns.firebreathing.first(text), match[2] == "1" {
            firebreathing = EngineCost(match[1])
            return true
        }
        if text.hasPrefix("creatures your opponents control enter tapped") {
            opponentsEnterTapped = true
            return true
        }
        if text.hasPrefix("each creature you control with a +1/+1 counter on it has ") {
            let keywords = Abilities.parse(String(text.dropFirst("each creature you control with a +1/+1 counter on it has ".count)))
            if !keywords.isEmpty {
                anthems.append(Anthem(keywords: keywords, countersOnly: true))
                return true
            }
        }
        if text == "whenever ~ or another nontoken creature you control dies, return that card to the battlefield under your control at the beginning of the next end step." {
            returnsDying = true
            return true
        }
        return nil
    }

    @inline(never)
    mutating func readStage4(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        if (text.contains("would create one or more tokens") || text.contains("tokens would be created under your control"))
            && text.contains("twice that many") && !text.contains("until end of turn") {
            // Anointed Procession, Parallel Lives: dvojnásobek žetonů.
            tokenDoubler = true
            return true
        }
        if text.contains("+1/+1 counters would be put on") || text.contains("+1/+1 counters would be put on a creature")
            || text.contains("counters would be put on a permanent you control")
            || text.contains("counters would be put on an artifact or creature you control") {
            // Hardened Scales („that many plus one“), Doubling Season / Branching Evolution („twice that many“).
            if text.contains("plus one") { counterBonus += 1 }
            if text.contains("twice that many") { counterDoubler = true }
            return counterBonus > 0 || counterDoubler
        }
        if let scaling = readScaling(text) {
            self.scaling = scaling
            return true
        }
        if text.hasPrefix("ward ") || text.hasPrefix("ward—") {
            // „Ward {2}“ = mana navíc za zamíření, „Ward—Sacrifice …“ nebo „Ward—Pay 3 life“ = jiný náklad.
            if let cost = Patterns.wardMana.first(text) {
                ward = .mana(Int(cost[1]) ?? 2)
            } else {
                ward = .other
            }
            return true
        }
        if text.hasPrefix("whenever a creature you control attacks alone, ") {
            let rest = String(text.dropFirst("whenever a creature you control attacks alone, ".count))
            if let match = Patterns.aloneBonus.first(rest) {
                alonePower += Int(match[1]) ?? 0
                aloneToughness += Int(match[2]) ?? 0
                aloneKeywords.formUnion(Abilities.parse(match[3]))
                return true
            }
            if rest.hasPrefix("that creature gains ") && rest.hasSuffix("until end of turn.") {
                let keywords = Abilities.parse(rest)
                aloneKeywords.formUnion(keywords)
                return !keywords.isEmpty
            }
        }
        // Schopnosti s číslem nebo nákladem, které engine hraje (zbytek řádku dořeší `isKeywordLine`).
        if let match = Patterns.toxic.first(text) { toxic = Int(match[1]) ?? 1 }
        if let match = Patterns.annihilator.first(text) { annihilator = Int(match[1]) ?? 1 }
        if text.split(separator: ",").contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("convoke") }) { convoke = true }
        if let match = Patterns.cycling.first(text) {
            cycling = EngineCost(match[2])
            let kind = match[1].trimmingCharacters(in: .whitespaces)
            landcycling = kind.hasSuffix("land") || ["plains", "island", "swamp", "mountain", "forest", "basic land"].contains(kind)
        }
        if let match = Patterns.flashback.first(text) { flashback = EngineCost(match[1]) }
        if let match = Patterns.morph.first(text) {
            morph = EngineCost(match[2])
            megamorph = match[1] == "megamorph"
            disguise = match[1] == "disguise"
            return true
        }
        if let match = Patterns.godDevotion.first(text) {
            let letters = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"]
            let colors = [match[1], match[2]].compactMap { letters[$0] }
            devotionCreature = (ManaBit.mask(colors), number(match[3]))
            return true
        }
        if let match = Patterns.suspend.first(text) {
            suspend = (Int(match[1]) ?? 1, EngineCost(match[2]))
            return true
        }
        if let match = Patterns.kicker.first(text) {
            kicker = EngineCost(match[1])
            return true
        }
        return nil
    }
}
