import Foundation

// Schopnosti karty: hřbitov, posílení ostatních, zlevnění, spouštěče, protikouzla a řádky klíčových slov.

extension EngineCard {
    /// Schopnost ze hřbitova; `nil` = odstavec takovou schopností není (nebo jí engine nerozumí).
    func readGraveyardAbility(_ text: String) -> GraveyardAbility? {
        if let match = Patterns.graveyardKeyword.first(text) {
            let cost = EngineCost(match[2])
            switch match[1] {
            case "unearth": return isCreature ? GraveyardAbility(cost: cost, kind: .unearth) : nil
            case "embalm": return GraveyardAbility(cost: cost, kind: .embalm(eternalize: false))
            case "eternalize": return GraveyardAbility(cost: cost, kind: .embalm(eternalize: true))
            case "encore": return GraveyardAbility(cost: cost, kind: .encore)
            case "scavenge": return GraveyardAbility(cost: cost, kind: .scavenge)
            default: return nil
            }
        }
        if let match = Patterns.graveyardExile.first(text) {
            let effects = parseEffects(match[2])
            return effects.isEmpty || text.contains("activate only if") ? nil : GraveyardAbility(cost: EngineCost(match[1]), kind: .exileFor(effects))
        }
        if let match = Patterns.graveyardReturn.first(text), !text.contains("activate only if") {
            return GraveyardAbility(cost: EngineCost(match[1]), kind: .returnSelf(toBattlefield: match[2] == "the battlefield"))
        }
        return nil
    }

    /// Druh kouzla ve „whenever you cast a/an [druh] spell“: typy, barvy, vícebarevné, bezbarvé, podtyp.
    mutating func readCastFilter(_ what: String) -> Bool {
        switch what {
        case "": return true
        case "noncreature": castExcept = .creature; return true
        case "instant or sorcery": castOnly = [.instant, .sorcery]; return true
        case "historic": castHistoric = true; return true
        case "adventure instant or sorcery": castOnly = [.instant, .sorcery]; castAdventure = true; return true
        default: break
        }
        let colorNames: [String: ManaMask] = [
            "white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green,
        ]
        let words = what.split(separator: " ").map(String.init).filter { $0 != "or" && $0 != "and" }
        for word in words {
            if let color = colorNames[word] {
                castColors |= color
            } else if word == "multicolored" {
                castMulticolored = true
            } else if word == "colorless" {
                castColorless = true
            } else if ["creature", "artifact", "enchantment", "instant", "sorcery", "planeswalker"].contains(word) {
                castOnly.formUnion(cardTypes(word))
            } else if words.count == 1, !["legendary", "historic", "kicked", "modified", "outlaw", "party", "permanent", "nonland"].contains(word),
                      !word.hasPrefix("non") {
                castSubtypes.append(word)
            } else {
                return false
            }
        }
        return true
    }

    func anthem(_ other: String, _ kind: String, keywords: String) -> Anthem? {
        let word = kind.trimmingCharacters(in: .whitespaces)
        var anthem = Anthem(keywords: Abilities.parse(keywords), othersOnly: !other.isEmpty)
        if word == "tapped" || word == "untapped" {
            // Saryth: jen schopnosti, bonus k síle by závisel na klepnutí i mezi přepočty.
            guard !anthem.keywords.isEmpty else { return nil }
            anthem.tappedOnly = word == "tapped"
            anthem.untappedOnly = word == "untapped"
            return anthem
        }
        if word == "attacking" || word == "colorless" {
            guard onlyKeywords(keywords) else { return nil }
            anthem.attackingOnly = word == "attacking"
            anthem.colorlessOnly = word == "colorless"
            return anthem
        }
        if ["attacking", "blocking", "enchanted", "equipped"].contains(word) { return nil }
        // Schopnosti musí být jen výčet známých schopností („first strike and equip abilities … cost less“ ne).
        if !onlyKeywords(keywords) { return nil }
        // Barva, legendární, historický, artefakt, netoken: přesný filtr; jiné přívlastky (snow, outlaw…) neumíme.
        if ["white", "blue", "black", "red", "green", "legendary", "historic", "artifact", "enchantment", "nontoken"].contains(word) {
            anthem.kind = permanentFilter(word)
            return anthem
        }
        if ["colorless", "snow", "multicolored", "monocolored", "outlaw", "modified", "nonland", "noncreature", "and"].contains(word) { return nil }
        if !word.isEmpty && !colorWords.contains(word) && !["token", "nontoken", "other"].contains(word) {
            anthem.subtype = word
        }
        if word == "other" { anthem.othersOnly = true }
        if word == "token" { anthem.tokensOnly = true }
        if word == "flying" {
            anthem.flyingOnly = true
            anthem.subtype = nil
        }
        return anthem
    }

    /// Na co platí sleva z „… spells you cast cost {N} less“; `nil` = druh, který engine nerozezná (barva, zvolený typ).
    func costReduction(_ kind: String, notFromHand: Bool) -> CostReduction? {
        var reduction = CostReduction(notFromHand: notFromHand)
        let words = kind.replacingOccurrences(of: " spells and ", with: " and ").replacingOccurrences(of: " spells", with: "")
            .split(separator: " ").map(String.init).filter { $0 != "and" && $0 != "or" }
        let typeWords: [String: CardTypes] = [
            "instant": .instant, "sorcery": .sorcery, "artifact": .artifact, "enchantment": .enchantment,
            "creature": .creature, "planeswalker": .planeswalker,
        ]
        for word in words {
            if let type = typeWords[word] {
                reduction.types.insert(type)
            } else if word == "noncreature" {
                reduction.except.insert(.creature)
            } else if colorWords.contains(word) {
                // „White creature spells“: barvu engine nehlídá, balíček s takovou kartou je skoro celý v té barvě.
                continue
            } else if word == "colorless" || word == "multicolored" {
                return nil
            } else {
                reduction.subtypes.append(word)
            }
        }
        return reduction
    }

    /// Uloží efekty pod spouštěč podle začátku věty. `false` = spouštěč engine nezná.
    mutating func store(trigger text: String, effects: [Effect]) -> Bool {
        guard let comma = text.firstIndex(of: ",") else { return false }
        let head = String(text[..<comma])
        if storeQueue(head: head, effects: effects) { return true }
        func add(_ event: TriggerEvent) { triggers[event, default: []] += effects }
        // Spouštěče na cizí krok nebo cizí akci: „that player“ / „they“ je hráč, který ho spustil. Engine ten údaj
        // do efektu nepředává, takže takovou větu raději nepřečte, než aby zranění nebo líznutí šlo jinému hráči.
        let body = text[text.index(after: comma)...]
        let mentionsTrigger = body.contains("that player") || body.contains(" they ") || body.contains(" their ") || body.contains("unless")
        let playerContext = ["at the beginning of each", "at the beginning of the end step", "whenever an opponent draws", "whenever an opponent discards",
                             "at the beginning of combat on each opponent's turn"].contains { head.hasPrefix($0) }
        if playerContext && mentionsTrigger { return false }
        func starts(_ prefixes: String...) -> Bool { prefixes.contains { head.hasPrefix($0) } }
        if starts("when you cast ~") {
            // Spouštěč při seslání (Sauron, Lord of the Rings): engine ho vyhodnotí při příchodu.
            add(.etb)
        } else if starts("when ~ enters", "whenever ~ enters") {
            add(.etb)
            if head.contains("or attacks") { add(.attack) }
            if head.contains("or dies") || head.contains("or leaves") { add(.dies) }
        } else if starts("whenever ~ attacks", "whenever ~ and at least") {
            add(.attack)
        } else if starts("when ~ dies", "whenever ~ dies", "when ~ leaves the battlefield", "when ~ is put into a graveyard from the battlefield") {
            add(.dies)
        } else if starts("at the beginning of your upkeep", "at the beginning of combat on your turn", "at the beginning of your precombat main phase",
                         "at the beginning of your draw step", "at the beginning of your first main phase") {
            add(.upkeep)
        } else if starts("at the beginning of each upkeep", "at the beginning of each player's upkeep", "at the beginning of each combat") {
            add(.eachUpkeep)
        } else if starts("at the beginning of each opponent's upkeep", "at the beginning of combat on each opponent's turn") {
            add(.opponentUpkeep)
        } else if starts("at the beginning of your end step", "at the beginning of your second main phase", "at the beginning of your postcombat main phase",
                         "at the beginning of each of your postcombat main phases") {
            add(.endStep)
        } else if starts("at the beginning of each end step", "at the beginning of the end step", "at the beginning of each player's end step") {
            add(.eachEndStep)
        } else if starts("at the beginning of each opponent's end step") {
            add(.opponentEndStep)
        } else if head == "whenever ~ is dealt damage" || head == "enrage — whenever ~ is dealt damage" {
            add(.dealtDamage)
        } else if head == "whenever ~ blocks" {
            add(.blocks)
        } else if head == "whenever ~ becomes blocked" {
            add(.becomesBlocked)
        } else if head == "whenever ~ blocks or becomes blocked" {
            add(.blocks)
            add(.becomesBlocked)
        } else if head == "whenever you discard a card" || head == "whenever you cycle or discard a card" {
            add(.discard)
        } else if head == "whenever an opponent discards a card" {
            add(.opponentDiscards)
        } else if head == "whenever an opponent draws a card" {
            add(.opponentDraws)
        } else if starts("whenever ~ deals combat damage to a player", "whenever ~ deals combat damage to an opponent",
                         "whenever ~ deals combat damage to one or more", "whenever ~ deals damage to a player", "whenever ~ deals damage to an opponent") {
            add(.combatDamage)
        } else if starts("whenever equipped creature deals combat damage to a player", "whenever enchanted creature deals combat damage to a player",
                         "whenever equipped creature deals combat damage to an opponent", "whenever enchanted creature deals damage to a player") {
            add(.hostCombatDamage)
        } else if starts("whenever equipped creature attacks", "whenever enchanted creature attacks") {
            add(.hostAttacks)
        } else if starts("whenever equipped creature dies", "when enchanted creature dies", "whenever enchanted creature dies") {
            add(.hostDies)
        } else if starts("whenever one or more creatures you control deal combat damage to a player",
                         "whenever one or more creatures you control deal combat damage to one or more") {
            add(.groupCombatDamage)
        } else if let match = Patterns.groupDamage.first(head) {
            let word = singular(match[1].replacingOccurrences(of: " creatures", with: "").replacingOccurrences(of: " creature", with: ""))
            guard !colorWords.contains(word) || word == "artifact" || word == "colorless" else { return false }
            groupDamageFilter = word
            add(.groupCombatDamage)
        } else if starts("whenever a creature you control with a +1/+1 counter on it deals combat damage to a player") {
            teamDamageCountersOnly = true
            add(.teamCombatDamage)
        } else if starts("whenever a creature you control deals combat damage to a player",
                         "whenever a creature you control deals combat damage to an opponent") {
            add(.teamCombatDamage)
        } else if starts("whenever a land enters under your control", "whenever a land you control enters") {
            add(.landfall)
        } else if starts("whenever another creature enters under your control", "whenever a creature enters under your control",
                         "whenever another creature you control enters", "whenever a creature you control enters", "whenever a nontoken creature enters under your control", "whenever another nontoken creature you control enters",
                         "whenever a nontoken creature you control enters", "whenever a creature you control with power", "whenever another creature you control with power",
                         "whenever ~ or another creature you control enters",
                         "whenever ~ or another creature enters under your control") {
            add(.creatureEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if let match = Patterns.tribalEnters.first(head),
                  !["artifact", "enchantment", "land", "permanent", "token", "nontoken", "white", "blue", "black", "red", "green", "colorless"].contains(match[1]) {
            entersFilter = singular(match[1])
            add(.creatureEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if starts("whenever an artifact you control enters", "whenever another artifact you control enters", "whenever an artifact enters under your control",
                         "whenever one or more artifacts you control enter", "whenever ~ or another artifact you control enters") {
            add(.artifactEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if starts("whenever an enchantment you control enters", "whenever another enchantment you control enters",
                         "whenever an enchantment enters under your control", "whenever ~ or another enchantment you control enters") {
            add(.enchantmentEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if let match = Patterns.tribalDies.first(head), !["creature", "nontoken", "artifact", "permanent", "token"].contains(match[1]) {
            diesFilter = singular(match[1])
            add(.creatureDies)
        } else if starts("whenever another creature you control dies", "whenever a creature you control dies",
                         "whenever ~ or another creature you control dies",
                         "whenever a nontoken creature you control dies", "whenever another nontoken creature you control dies") {
            add(.creatureDies)
            if head.hasPrefix("whenever ~ or another") { add(.dies) }
        } else if starts("whenever a commander an opponent controls dies", "whenever a commander an opponent controls is put into") {
            add(.opponentCommanderDies)
        } else if starts("when ~ becomes monstrous") {
            add(.becomesMonstrous)
        } else if starts("whenever the ring tempts you", "whenever you choose a creature as your ring-bearer") {
            add(.ringTempts)
        } else if starts("whenever an army you control deals combat damage to a player", "whenever an army you control deals combat damage to an opponent") {
            add(.armyCombatDamage)
        } else if starts("whenever you attack") {
            add(.youAttack)
        } else if starts("whenever you gain life") {
            add(.gainLife)
        } else if starts("whenever you draw a card", "whenever you draw your second card") {
            add(.drawCard)
        } else if starts("whenever an opponent casts a spell", "whenever an opponent casts an instant or sorcery spell",
                         "whenever an opponent casts a noncreature spell", "whenever a player casts a spell") {
            add(.opponentCasts)
            if head.hasPrefix("whenever a player") { add(.cast) }
        } else if var watch = watchHead(head) {
            // Odchod z bojiště nese stav odcházejícího objektu („if it was attacking“, „otherwise“), který engine
            // efektu nepředává: takovou větu raději nepřečte, než aby provedl obě větve.
            if watch.event == .leaves, body.contains("if it was") || body.contains("otherwise") { return false }
            watch.effects = effects
            watches.append(watch)
            if head.hasPrefix("whenever ~ or ") {
                switch watch.event {
                case .enters: add(.etb)
                case .dies: add(.dies)
                case .attacks: add(.attack)
                case .leaves: leavesEffects += effects
                case .becomesTapped, .sacrificed: break
                }
            }
        } else {
            return false
        }
        return true
    }

    mutating func readCounter(_ text: String) {
        guard let match = Patterns.counterSpell.first(text) else { return }
        var spec = CounterSpec()
        let what = match[1]
        if what.contains("noncreature") {
            spec.except = .creature
        } else if what.contains("creature") {
            spec.only = .creature
        } else if what.contains("instant") || what.contains("sorcery") {
            spec.only = [.instant, .sorcery]
        } else if what.contains("artifact") || what.contains("enchantment") {
            spec.only = cardTypes(what)
        }
        if let pays = Patterns.unlessPays.first(text) { spec.unlessPays = Int(pays[1]) ?? 3 }
        counter = spec
    }

    /// Řádek jen ze schopností ze slovníku („Flying, vigilance“, „Ward {2}“, „Cycling {2}“).
    mutating func isKeywordLine(_ text: String) -> Bool {
        // Ochrana před barvami a landwalk na základní typ engine v boji hraje (CR 702.16, 702.14).
        for part in text.split(separator: ",").map({ $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }) {
            if part.hasPrefix("protection from "), let colors = protectionColorList(String(part.dropFirst("protection from ".count))) {
                protectionColors |= colors
            } else if let land = ["islandwalk": "island", "swampwalk": "swamp", "forestwalk": "forest", "mountainwalk": "mountain",
                                  "plainswalk": "plains"][part] {
                landwalk.append(land)
            }
        }
        // Schopnost s nákladem nebo parametrem („cycling {2}“, „flashback—{1}{u}, pay 3 life“, „ward {2}“).
        let head = text.split(whereSeparator: { $0 == " " || $0 == "—" || $0 == "." }).prefix(2).map(String.init)
        if let first = head.first {
            let two = head.joined(separator: " ")
            let listed = minorKeywords.contains(first) || minorKeywords.contains(two) || first.hasSuffix("cycling") || first.hasSuffix("walk")
            if listed && (text.count <= 40 || text.contains("{") && text.count <= 90 || text.contains("—") && text.count <= 90) {
                if playedKeywords.contains(first) { keywords.formUnion(Abilities.parse(first)) }
                return true
            }
        }
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else { return false }
        var found: Abilities = []
        for part in parts {
            let cleaned = part.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let words = cleaned.split(separator: " ").map(String.init)
            guard let first = words.first, words.count <= 4 else { return false }
            let two = words.prefix(2).joined(separator: " ")
            if playedKeywords.contains(cleaned) || playedKeywords.contains(two) || playedKeywords.contains(first) {
                found.formUnion(Abilities.parse(cleaned))
            } else if !(minorKeywords.contains(cleaned) || minorKeywords.contains(two) || minorKeywords.contains(first)) {
                return false
            }
        }
        keywords.formUnion(found)
        return true
    }
}
