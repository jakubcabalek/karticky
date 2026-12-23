import Foundation

// Čtení jednoho odstavce karty, kroky 5–8 (pokračování EngineCardParagraphs.swift).

extension EngineCard {
    @inline(never)
    mutating func readStage5(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Kicker: „when ~ enters, if it was kicked, …“ a „if ~ was kicked, …“ (bez „instead“, to je jiná verze efektu).
        if text.hasPrefix("when ~ enters, if it was kicked, ") {
            let effects = parseEffects(String(text.dropFirst("when ~ enters, if it was kicked, ".count)))
            kickedEnters += effects
            return !effects.isEmpty
        }
        if let range = text.range(of: "if ~ was kicked, "), !text.contains("instead"), !text.contains("for each time") {
            let kicked = parseEffects(String(text[range.upperBound...]))
            let base = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            guard !kicked.isEmpty else { return false }
            // U permanentu („it enters with three +1/+1 counters“) se efekt provede při příchodu.
            if types.contains(.instant) || types.contains(.sorcery) { kickedEffects += kicked } else { kickedEnters += kicked }
            if base.isEmpty { return true }
            return read(base, bullets: [])
        }
        if let match = Patterns.mutate.first(text) {
            mutate = EngineCost(match[1])
            return true
        }
        if text.hasPrefix("whenever ~ mutates, ") {
            let effects = parseEffects(String(text.dropFirst("whenever ~ mutates, ".count)))
            triggers[.mutates, default: []] += effects
            return !effects.isEmpty
        }
        if text.hasPrefix("when ~ is turned face up, ") {
            let effects = parseEffects(String(text.dropFirst("when ~ is turned face up, ".count)))
            triggers[.turnedFaceUp, default: []] += effects
            return !effects.isEmpty
        }
        if isKeywordLine(text) { return true }
        if text.hasPrefix("if you control a commander,") && text.contains("without paying its mana cost") {
            freeWithCommander = true
            return true
        }
        // Kouzlo, které se po vyhodnocení samo vyhostí (Reconstruct History, Finale of Revelation).
        if text == "exile ~." || text == "split second" { return true }
        // Kouzla z vršku knihovny (CR 601.3: seslat odjinud než z ruky jen s dovolením efektu).
        if text.hasPrefix("play lands and cast spells from the top of your library") {
            landsFromLibrary = true
            castFromTop = TopCast()
            return true
        }
        if let match = Patterns.castFromTop.first(text), let top = topCast(match[1], minPower: match[2]) {
            castFromTop = top
            return true
        }
        if text.hasPrefix("play lands from your graveyard") || text.hasPrefix("play lands from the top of your library") {
            if text.contains("graveyard") { landsFromGraveyard = true } else { landsFromLibrary = true }
            return true
        }
        if text.hasPrefix("creatures with power less than ~'s power can't block it") {
            keywords.insert(.smallCantBlock)
            return true
        }
        if types.contains(.instant) || types.contains(.sorcery) {
            // „When you cycle ~, …“ a podobné spouštěče na kouzlech engine nehraje (a nesmí je přičíst ke kouzlu).
            if Patterns.trigger.matches(text) { return text.hasPrefix("when you cycle") }
            // „… instead …“ (threshold, kicker): vylepšená verze téhož efektu, základ už engine má.
            if !modes.isEmpty && text.contains(" instead") { return true }
            if text.contains("counter target") { readCounter(text) }
            let effects = parseEffects(text)
            if !effects.isEmpty {
                if modes.isEmpty { modes = [effects] } else { modes[0] += effects }
                return true
            }
            return text.contains("counter target") && counter != nil || isHarmless(text)
        }

        // Animate Dead a spol.: aura na kartu ve hřbitově = oživení při příchodu (bez aury na bytosti).
        if text.hasPrefix("enchant creature card in a graveyard") { return true }
        if text.contains("return enchanted creature card to the battlefield under your control") {
            triggers[.etb, default: []] += [.raise(.creature, toBattlefield: true, anyGraveyard: true)]
            return true
        }
        if text.hasPrefix("enchant ") {
            isAura = true
            if attach == nil { attach = Attach() }
            return true
        }
        return nil
    }

    @inline(never)
    mutating func readStage6(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Vrstvy 4, 6 a 7b u aur a vybavení (CR 613): nastavení základní síly, ztráta schopností, „je jen země“.
        if let match = Patterns.attachBase.first(text) {
            var bonus = attach ?? Attach()
            bonus.basePower = Int(match[3])
            bonus.baseToughness = Int(match[4])
            let granted = Abilities.parse(match[5])
            if !match[5].isEmpty && granted.isEmpty { return false }
            bonus.keywords.formUnion(granted)
            bonus.losesAbilities = !match[2].isEmpty || !match[6].isEmpty
            bonus.hostile = match[1] == "enchanted"
            attach = bonus
            return true
        }
        if Patterns.attachImprison.matches(text) {
            var bonus = attach ?? Attach()
            bonus.imprison = true
            bonus.hostile = true
            bonus.mana = [ManaBit.colorless]
            attach = bonus
            return true
        }
        if text.contains("equipped creature") || text.contains("enchanted creature") {
            var bonus = attach ?? Attach()
            var understood = false
            if let match = Patterns.attachStat.first(text) {
                let power = (Int(match[2]) ?? 0) * (match[1] == "-" ? -1 : 1)
                let toughness = (Int(match[4]) ?? 0) * (match[3] == "-" ? -1 : 1)
                bonus.power += power
                bonus.toughness += toughness
                bonus.keywords.formUnion(Abilities.parse(match[5]))
                if text.contains("enchanted") && (power < 0 || (toughness < 0 && power <= 0)) { bonus.hostile = true }
                understood = true
            } else if let match = Patterns.attachUnblockable.first(text), match[1].isEmpty || !Abilities.parse(match[1]).isEmpty {
                // Whispersilk Cloak: „equipped creature can't be blocked and has shroud“.
                bonus.keywords.formUnion(Abilities.parse(match[1]).union(.unblockable))
                understood = true
            } else if let match = Patterns.attachHas.first(text), !Abilities.parse(match[1]).isEmpty {
                bonus.keywords.formUnion(Abilities.parse(match[1]))
                understood = true
            }
            if text.contains("can't attack") || text.contains("can't block") || text.contains("doesn't untap") {
                bonus.hostile = true
                bonus.pacify = true
                understood = true
            }
            attach = bonus
            if understood { return true }
        }
        if text.contains("enchanted land") && text.contains("additional") {
            // Wild Growth a spol.: jako zdroj jedné many navíc.
            mana = [ManaBit.anyColor]
            return true
        }
        if let match = Patterns.fabricate.first(text), isCreature {
            // Fabricate: engine bere žetony na kartu (větší bytost místo Servo žetonů).
            enterCounters = .fixed(Int(match[1]) ?? 1)
            return true
        }
        if let match = Patterns.tribeEnterBonus.first(text), singular(match[1] + "s") == singular(match[2] + "s") || match[1] == match[2] {
            tribeEnterBonus = match[1]
            return true
        }
        if let match = Patterns.enterCounters.first(text) {
            enterCounters = amount(match[1])
            return true
        }
        if let match = Patterns.enterNamed.first(text), match[2] != "x" {
            enterNamed[match[2], default: 0] += number(match[1])
            return true
        }
        if let match = Patterns.namedScaling.first(text) {
            namedScaling = match[1]
            return true
        }
        if let match = Patterns.extraLand.first(text) {
            extraLands += number(match[1])
            return true
        }
        if text.hasPrefix("creatures can't attack you unless their controller pays")
            || (text.hasPrefix("creatures can't attack you or planeswalkers you control unless their controller pays {")
                && text.hasSuffix(" for each of those creatures.")) {
            // Phyrexian {w/p} jde zaplatit i životy: počítá se jako {1}.
            let symbol = manaSymbols(text).first ?? ""
            attackTax += Int(symbol) ?? (symbol.contains("/P") ? 1 : 2)
            return true
        }
        if readQueueStatic(text) { return true }
        if let match = Patterns.grantMana.first(text) {
            // „Other legendary creatures you control have vigilance and "{T}: Add one mana of any color."“
            var anthem = anthem(match[1], match[2], keywords: match[4]) ?? Anthem(othersOnly: !match[1].isEmpty)
            anthem.countersOnly = !match[3].isEmpty
            anthem.mana = match[5] == "one mana of any color" ? ManaBit.anyColor : ManaBit.mask([match[5].dropFirst().dropLast().uppercased()])
            anthems.append(anthem)
            return true
        }
        return nil
    }

    @inline(never)
    mutating func readStage7(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        if !text.contains("until end of turn") {
            let chosenType = text.contains("creatures you control of the chosen type") || text.contains("creatures of the chosen type you control")
            var text = text.replacingOccurrences(of: "creature tokens you control", with: "token creatures you control")
                .replacingOccurrences(of: "creatures you control of the chosen type", with: "creatures you control")
                .replacingOccurrences(of: "creatures of the chosen type you control", with: "creatures you control")
                .replacingOccurrences(of: "creatures you control of the chosen color", with: "creatures you control")
            // Podmínky trvalých bonusů: lieutenant, životy.
            var condition = Anthem()
            for prefix in ["lieutenant — as long as you control your commander, ", "as long as you control your commander, "] where text.hasPrefix(prefix) {
                condition.needsCommander = true
                text = String(text.dropFirst(prefix.count))
            }
            if let match = Patterns.lifeAboveStart.first(text) {
                condition.lifeAboveStart = Int(match[1])
                text = Patterns.lifeAboveStart.replace(text, with: "")
            }
            if let match = Patterns.minLifeSuffix.first(text) {
                condition.minLife = Int(match[1])
                text = Patterns.minLifeSuffix.replace(text, with: ".")
            }
            readAsLongAs(&text, &condition)
            if text.hasPrefix("during your turn, ") {
                condition.yourTurnOnly = true
                text = String(text.dropFirst("during your turn, ".count))
            }
            // „Goblins and Orcs you control have ward {2}“ (Saruman): ward pro zasažené bytosti.
            if let match = Patterns.wardAnthem.first(text) {
                let kinds = match[2].replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
                    .filter { !["and", "or", "creatures", "creature"].contains($0) }
                let cost = Int(match[3]) ?? 2
                if kinds.isEmpty {
                    anthems.append(Anthem(othersOnly: !match[1].isEmpty, ward: cost))
                } else {
                    for kind in kinds { anthems.append(Anthem(othersOnly: !match[1].isEmpty, subtype: singular(kind), ward: cost)) }
                }
                return true
            }
            // „Other Angels you control get +1/+1“: kmenový lord psaný množným číslem typu.
            if let match = Patterns.tribalLord.first(text), !["creatures", "permanents", "lands", "artifacts", "enchantments", "tokens"].contains(match[2]) {
                text = match[1] + singular(match[2]) + " creatures you control " + String(text.dropFirst(match[0].count))
            }
            text = text.replacingOccurrences(of: "creatures you control with flying", with: "flying creatures you control")
            var found: [Anthem] = []
            // „~ gets +2/+2 and creatures you control have vigilance“: bonus pro kartu samu a pro ostatní zvlášť.
            var parts = [text]
            if text.hasPrefix("~ gets "), let range = text.range(of: " and creatures you control have ") {
                parts = [String(text[..<range.lowerBound]), "creatures you control have " + text[range.upperBound...]]
            }
            for part in parts {
                if let bonus = selfBonusKeywords(part) {
                    var anthem = condition
                    anthem.selfOnly = true
                    anthem.power = bonus.power
                    anthem.toughness = bonus.toughness
                    anthem.keywords = bonus.keywords
                    found.append(anthem)
                } else if let keywords = selfKeywords(part) {
                    var anthem = condition
                    anthem.selfOnly = true
                    anthem.keywords = keywords
                    found.append(anthem)
                } else if let match = Patterns.selfBonus.first(part) {
                    var anthem = condition
                    anthem.selfOnly = true
                    anthem.power = Int(match[1]) ?? 0
                    anthem.toughness = Int(match[2]) ?? 0
                    found.append(anthem)
                } else if let match = Patterns.anthem.first(part), let parsed = anthem(match[1], match[2], keywords: match[5]) {
                    var anthem = parsed
                    anthem.power = Int(match[3]) ?? 0
                    anthem.toughness = Int(match[4]) ?? 0
                    found.append(anthem)
                } else if let match = Patterns.anthemKeywords.first(part), let anthem = anthem(match[1], match[2], keywords: match[3]),
                          !anthem.keywords.isEmpty {
                    found.append(anthem)
                } else {
                    found = []
                    break
                }
            }
            if !found.isEmpty {
                for var anthem in found {
                    anthem.minLife = condition.minLife
                    anthem.lifeAboveStart = condition.lifeAboveStart
                    anthem.needsCommander = condition.needsCommander
                    anthem.minCount = condition.minCount
                    anthem.minCountValue = condition.minCountValue
                    anthem.minCountOthers = condition.minCountOthers
                    anthem.yourTurnOnly = condition.yourTurnOnly
                    anthem.sourceState = condition.sourceState
                    // Odklepnutí se mezi přepočty mění: podle něj jde jen schopnost, ne síla.
                    if condition.untappedOnly && (anthem.power != 0 || anthem.toughness != 0) { return false }
                    anthem.minNoncreatureCasts = condition.minNoncreatureCasts
                    if condition.untappedOnly { anthem.untappedOnly = true }
                    // „Creatures you control of the chosen type“: podtyp dosadí permanent podle své volby.
                    if chosenType {
                        guard anthem.subtype == nil, !anthem.selfOnly else { return false }
                        anthem.subtype = chosenTypeMarker
                        choosesCreatureType = true
                    }
                    anthems.append(anthem)
                }
                return true
            }
        }
        if let match = Patterns.loyaltyAbility.first(text), types.contains(.planeswalker) {
            let effects = parseEffects(match[2])
            let delta = Int(match[1].replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "+", with: "")) ?? 0
            activated.append(Activated(loyalty: delta, effects: effects))
            return !effects.isEmpty || isHarmless(match[2])
        }
        return nil
    }

    @inline(never)
    mutating func readStage8(_ text: inout String, paragraph: String, bullets: [String]) -> Bool {
        if let match = Patterns.activatedCost.first(text), let hidden = Patterns.playHidden.first(match[2]) {
            // Hideaway (CR 702.75): podmínka je součást efektu, bez ní se nic nezahraje, AI tedy aktivuje, jen když platí.
            let costText = match[1]
            var ability = Activated(effects: [.playHidden])
            if !hidden[1].isEmpty {
                guard let condition = activationCondition(hidden[1]) else { return false }
                ability.limit = condition
            }
            ability.cost = EngineCost(costText.replacingOccurrences(of: "{t}", with: ""))
            ability.tap = costText.contains("{t}")
            activated.append(ability)
            return true
        }
        if let match = Patterns.anyCost.first(text), !match[2].hasPrefix("add "), let cost = activationCost(match[1]) {
            guard let (body, limit) = activationLimit(match[2]) else { return false }
            let effects = parseEffects(body)
            guard !effects.isEmpty else { return isHarmless(body) }
            var ability = cost
            ability.limit = limit
            ability.effects = effects
            activated.append(ability)
            return true
        }
        if let match = Patterns.activatedCost.first(text) {
            let costText = match[1]
            if match[2].hasPrefix("add ") {
                // Skript karty („{t}: a player of your choice adds {c}“ → „{t}: add {c}.“): mana z přepsané věty.
                if mana.isEmpty, costText == "{t}" { mana = scriptedMana(String(match[2].dropFirst(4))).map { ManaBit.mask($0) } }
                // „Sacrifice ~: add {r}{r}.“ (Catalyst Elemental): jednorázový zdroj jako Treasure, bez klepnutí.
                if mana.isEmpty, costText == "sacrifice ~", match[2].hasSuffix("."), !match[2].dropLast().contains(".") {
                    mana = scriptedMana(String(match[2].dropFirst(4).dropLast())).map { ManaBit.mask($0) }
                    sacrificeForMana = !mana.isEmpty
                    return sacrificeForMana
                }
                return !mana.isEmpty || costText.contains("{t}")
            }
            guard let (body, limit) = activationLimit(match[2]) else { return false }
            let effects = parseEffects(body)
            guard !effects.isEmpty, !costText.contains("pay") else { return isHarmless(body) }
            var ability = Activated(effects: effects)
            ability.limit = limit
            ability.cost = EngineCost(costText.replacingOccurrences(of: "{t}", with: ""))
            ability.tap = costText.contains("{t}")
            ability.sacrifice = costText.contains("sacrifice ~")
            activated.append(ability)
            return true
        }
        if let match = Patterns.castTrigger.first(text) {
            let what = match[1].trimmingCharacters(in: .whitespaces)
            var body = match[2]
            var counterCap: Int?
            if let cap = Patterns.castCounterCap.first(body), let limit = numberWords[cap[1]] {
                counterCap = limit
                body = String(body.dropFirst(cap[0].count))
            }
            let adventure = text.contains(" spell that has an adventure,")
            if !adventure, let comma = text.firstIndex(of: ","), text[..<comma].contains(" that ") { return false }
            let effects = parseEffects(body)
            guard !effects.isEmpty else { return false }
            var probe = self
            // Filtr kouzla na kartě je jen jeden: druhý spouštěč při seslání (Rin and Seri) jde do vlastního CastWatch.
            if triggers[.cast] == nil, probe.readCastFilter(what) {
                _ = readCastFilter(what)
            } else if let filter = spellFilter(what) {
                castWatches.append(CastWatch(filter: filter, effects: effects))
                return true
            } else {
                return false
            }
            if adventure { castAdventure = true }
            castCounterCap = counterCap
            if text.hasPrefix("whenever you cast your first") { castNth = 1 }
            if text.hasPrefix("whenever you cast your second") { castNth = 2 }
            triggers[.cast, default: []] += effects
            if match[2].contains("that spell's mana value") { castValueX = true }
            return true
        }
        let fullPartyCombat = "at the beginning of combat on your turn, if you have a full party, "
        if text.hasPrefix(fullPartyCombat) {
            switch text.dropFirst(fullPartyCombat.count) {
            case "target creature gets +1/+1 and gains flying until end of turn.":
                partyCombat = .targetCreature
            case "put a +1/+1 counter on each creature you control and those creatures gain deathtouch until end of turn.":
                partyCombat = .team
            default: return false
            }
            return true
        }
        if Patterns.trigger.matches(text) {
            var body = text
            var measure: Watch.Measure?
            for (phrase, kind) in [("life equal to that creature's toughness", Watch.Measure.toughness),
                                   ("life equal to that creature's power", .power)] where body.contains(phrase) {
                body = body.replacingOccurrences(of: phrase, with: "x life")
                measure = kind
            }
            // „…, where X is that creature's power“ (Kresh): X ze síly bytosti, která spouštěč spustila.
            if body.contains(", where x is that creature's power") {
                body = body.replacingOccurrences(of: ", where x is that creature's power", with: "")
                measure = .power
            }
            // „Whenever ~ attacks, it gets +1/+0“: „it“ je ~ samo.
            if ["whenever ~ attacks,", "whenever ~ blocks,", "whenever ~ becomes blocked,", "whenever ~ attacks or blocks,"].contains(where: body.hasPrefix) {
                body = body.replacingOccurrences(of: ", it gets ", with: ", ~ gets ").replacingOccurrences(of: ", it gains ", with: ", ~ gains ")
            }
            let once = body.hasSuffix(" this ability triggers only once each turn.")
            if once { body = String(body.dropLast(" this ability triggers only once each turn.".count)) }
            // Hlava „whenever you draw a card“ sama obsahuje „draw a card“: efekty se čtou až za ní, jinak by
            // spouštěč na líznutí znovu lízal (Dream Trawler: nekonečné lízání a došlá knihovna).
            var effectText = body
            if let comma = body.firstIndex(of: ","), body[..<comma].contains(" draw") {
                effectText = String(body[body.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            }
            let effects = parseEffects(effectText)
            guard !effects.isEmpty else { return isHarmless(text) }
            // X z permanentu nebo „jednou za tah“ umí jen obecný spouštěč: zkus ho dřív než pevné hlavy (Trostani).
            if measure != nil || once, let comma = body.firstIndex(of: ","), var watch = watchHead(String(body[..<comma])) {
                watch.effects = effects
                watch.x = measure
                watch.oncePerTurn = once
                watches.append(watch)
                return true
            }
            let before = watches.count
            guard store(trigger: body, effects: effects) else { return false }
            if watches.count > before {
                watches[watches.count - 1].x = measure
                watches[watches.count - 1].oncePerTurn = once
            } else if measure != nil || once {
                // Jen obecné spouštěče umí X z permanentu a „jednou za tah“; jinde by to bylo nepřesné.
                return false
            }
            return true
        }
        return isHarmless(text)
    }
}
