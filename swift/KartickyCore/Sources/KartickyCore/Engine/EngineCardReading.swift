import Foundation

// Karta enginu z dat karty: rozdělí text na odstavce a každý předá čtení (EngineCardParagraphs*.swift).

extension EngineCard {
    /// Karta z dat (`CardPrinting`): čte přední stranu.
    init(_ card: CardPrinting, commanderIdentity: Set<String> = [], scripts: Bool = true) {
        // Čtení textu je hluboké (emblém a zadní strana čtou další kartu rekurzivně) a v Debug buildu má velké rámce,
        // proto běží na vlákně s velkým zásobníkem (`onLargeStack`); vnořené čtení už na něm zůstává.
        self = onLargeStack { EngineCard(parsing: card, commanderIdentity: commanderIdentity, scripts: scripts) }
    }

    private init(parsing card: CardPrinting, commanderIdentity: Set<String>, scripts: Bool) {
        let front = card.typeLine.components(separatedBy: " // ")[0]
        let shortName = card.name.components(separatedBy: " // ")[0]
        self.init(name: card.name)
        cost = EngineCost(card.manaCost)
        manaValue = cost.total
        noManaCost = card.manaCost.isEmpty && !front.contains("Land")
        let halves = front.components(separatedBy: " — ")
        let typeWords = halves[0]
        typesInGraveyard = Self.printedCardTypes(in: typeWords)
        types = typesInGraveyard.subtracting(.kindred)
        // CR 709.4: split má ve hřbitově vlastnosti obou polovin. Ostatní karty používají přední stranu.
        layout = card.json["layout"]?.stringValue ?? ""
        if let back = card.typeLine.components(separatedBy: " // ").dropFirst().first,
           layout == "split" || (layout.isEmpty && card.manaCost.contains(" // ")) {
            typesInGraveyard.formUnion(Self.printedCardTypes(in: back.components(separatedBy: " — ")[0]))
        }
        legendary = containsWord(typeWords, "Legendary")
        basic = containsWord(typeWords, "Basic")
        subtypes = halves.count > 1 ? halves[1].lowercased().split(separator: " ").map(String.init) : []
        // „*“ (síla podle počtu něčeho) engine nepočítá: bere se jako 3.
        power = Int(card.power ?? "") ?? (card.power != nil ? 3 : 0)
        toughness = Int(card.toughness ?? "") ?? (card.toughness != nil ? 3 : 0)
        loyalty = Int(card.json["loyalty"]?.stringValue ?? "") ?? (types.contains(.planeswalker) ? 3 : 0)
        entersTapped = KartickyCore.entersTapped(card)
        // Check land (Castle Locthwain, Dragonskull Summit): klepnutá jen bez země daného typu (CR 614.1d).
        if !entersTapped, let match = Patterns.tappedUnlessLand.first((card.oracleText ?? "").lowercased()) {
            tappedUnless = [match[1], match[2]].filter { !$0.isEmpty }
        }
        mana = manaProduction(card, commanderIdentity: commanderIdentity).map { ManaBit.mask($0) }
        for keyword in card.keywords {
            keywords.formUnion(Abilities.parse(keyword.lowercased()))
        }
        colors = ManaBit.mask(card.colors)
        // Data bez barev (precony z MTGJSON): barva z manové ceny (CR 202.2), hybrid má obě.
        if colors == 0 { colors = cost.colored.reduce(0) { $0 | $1 } & ManaBit.anyColor }
        cascade = card.keywords.contains("Cascade")
        storm = card.keywords.contains("Storm")
        changeling = card.keywords.contains("Changeling")

        let raw = (card.oracleText ?? "").components(separatedBy: "\n//\n")[0]
        var text = Patterns.reminder.regex(raw).lowercased()
        for name in [shortName.lowercased(), shortName.components(separatedBy: ",")[0].lowercased()] where name.count > 2 {
            text = text.replacingOccurrences(of: name, with: "~")
        }
        // CR 201.5c: legenda se v textu jmenuje i zkráceně („Daxos“ za „Daxos of Meletis“, „Kefnet“ za „Kefnet the Mindful“).
        if legendary, let short = Self.legendShortName(shortName), let pattern = try? NSRegularExpression(
            pattern: "(?<![\\p{L}\\-'])" + NSRegularExpression.escapedPattern(for: short) + "(?![\\p{L}\\-'])"
        ) {
            text = pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "~")
        }
        for alias in ["this creature", "this artifact", "this enchantment", "this land", "this permanent", "this vehicle",
                      "this equipment", "this aura", "this planeswalker", "this saga", "this spell", "this card",
                      "this siege", "this battle", "this spacecraft", "this class", "this case", "this room", "this kindred",
                      "this background", "this role", "this token", "this door", "this attraction", "this contraption"] {
            text = text.replacingOccurrences(of: alias, with: "~")
        }
        text = text.replacingOccurrences(of: "enters the battlefield", with: "enters")
        // Converge a „where X is the number of creatures on the battlefield“: X bez {X} v ceně jako odhad.
        if !cost.hasX {
            var estimate: Int?
            if text.contains("number of colors of mana spent") {
                let identity = commanderIdentity.isEmpty ? Set(card.colorIdentity) : commanderIdentity
                estimate = max(2, min(3, identity.count))
            } else if text.contains("where x is the number of creatures on the battlefield") {
                estimate = 4
            }
            if let estimate { text = Patterns.bareX.replace(text, with: String(estimate)) }
        }
        if text.contains("can't be blocked") && !text.contains("can't be blocked by") && !text.contains("can't be blocked except")
            && !text.contains("target") && isCreature {
            keywords.insert(.unblockable)
        }

        var known = 0
        var unknown = 0
        var paragraphs = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // „Choose one —“ a odrážky: režimy jako samostatné odstavce za hlavičkou.
        var index = 0
        // Class a level up: stav karty před první úrovní a rozpracovaná úroveň / pás.
        var levelBase: EngineCard?
        var levels: [ClassLevel] = []
        var bands: [LevelBand] = []
        var pendingLevel: (level: Int, cost: EngineCost)?
        var pendingBand: Int?
        func closeLevel(_ current: EngineCard) {
            var model = current
            model.finish(card, known: known, unknown: unknown)
            if let pending = pendingLevel { levels.append(ClassLevel(level: pending.level, cost: pending.cost, model: model)) }
            if let pending = pendingBand { bands.append(LevelBand(minimum: pending, model: model)) }
        }
        while index < paragraphs.count {
            let paragraph = paragraphs[index]
            if let match = Patterns.classLevel.first(paragraph) {
                if levelBase == nil { levelBase = self } else { closeLevel(self) }
                pendingLevel = (Int(match[2]) ?? 2, EngineCost(match[1]))
                known += 1
                index += 1
                continue
            }
            if let match = Patterns.levelBand.first(paragraph) {
                if levelBase == nil { levelBase = self } else { closeLevel(self) }
                // Pásy se nesčítají (CR 711.2a): každý začíná od karty bez pásu.
                self = levelBase!
                pendingBand = Int(match[1]) ?? 1
                known += 1
                index += 1
                continue
            }
            if pendingBand != nil, let match = Patterns.bandStats.first(paragraph) {
                power = Int(match[1]) ?? power
                toughness = Int(match[2]) ?? toughness
                index += 1
                continue
            }
            var bullets: [String] = []
            // Odrážky režimů a řádky tabulky hodu kostkou („1—9 | …“) patří k předchozímu odstavci.
            while index + 1 < paragraphs.count, paragraphs[index + 1].hasPrefix("•")
                    || Patterns.rollDie.matches(paragraph) && Patterns.diceRow.matches(paragraphs[index + 1])
                    && !paragraph.contains(": roll") {
                if !paragraphs[index + 1].hasPrefix("•") {
                    bullets.append(paragraphs[index + 1])
                    paragraphs.remove(at: index + 1)
                    continue
                }
                bullets.append(String(paragraphs[index + 1].dropFirst()).trimmingCharacters(in: .whitespaces))
                paragraphs.remove(at: index + 1)
            }
            if scripts, let script = CardScripts.lines[card.name]?[paragraph] {
                // Ručně přepsaná věta (viz `CardScripts`): každý řádek musí engine přečíst.
                if script.allSatisfy({ read($0, bullets: []) }) {
                    known += 1
                } else {
                    unknown += 1
                    unread.append(paragraph)
                }
            } else if read(paragraph, bullets: bullets) {
                known += 1
            } else {
                unknown += 1
                unread.append(paragraph)
            }
            index += 1
        }
        if let base = levelBase {
            closeLevel(self)
            self = base
            classLevels = levels
            levelBands = bands
        }
        finish(card, known: known, unknown: unknown)
        faces = Self.backFace(card, commanderIdentity: commanderIdentity, scripts: scripts).map { [$0] } ?? []
        // Kouzlo adventure (CR 715.3) je pořád „Adventure spell“: Lucky Clover a Edgewall Innkeeper ho poznají podle layoutu.
        if layout == "adventure" { faces = faces.map { face in var face = face; face.layout = layout; return face } }
    }

    /// Druhá strana z dat (`back` z MTGJSON nebo Scryfallu, text za „//“). Bez síly a odolnosti u bytosti ji nejde
    /// zahrát přesně, takže chybí.
    private static func backFace(_ card: CardPrinting, commanderIdentity: Set<String>, scripts: Bool) -> EngineCard? {
        guard let back = card.json["back"]?.objectValue, let name = back["name"]?.stringValue,
              let type = back["typeLine"]?.stringValue else { return nil }
        let parts = (card.oracleText ?? "").components(separatedBy: "\n//\n")
        if type.contains("Creature") && back["power"] == nil { return nil }
        var json: [String: JSONValue] = [
            "id": .string(card.id + ":back"), "name": .string(name), "typeLine": .string(type),
            "manaCost": back["manaCost"] ?? .string(""), "colorIdentity": card.json["colorIdentity"] ?? .array([]),
            "keywords": .array([]),
        ]
        if parts.count > 1 { json["oracleText"] = .string(parts[1]) }
        for key in ["power", "toughness", "loyalty"] { if let value = back[key] { json[key] = value } }
        return EngineCard(CardPrinting(json: json), commanderIdentity: commanderIdentity, scripts: scripts)
    }

    /// Dopočty po přečtení odstavců (podpora, statické schopnosti, hodnota).
    private mutating func finish(_ card: CardPrinting, known: Int, unknown: Int) {
        if scaling != nil {
            // Hvězdička v síle (*/*, */4, 1+*) se počítá jako 0 (nebo 1) a celý počet přidá `scaling`.
            if card.power?.contains("*") == true { power = card.power == "1+*" ? 1 : 0 }
            if card.toughness?.contains("*") == true { toughness = card.toughness == "1+*" ? 1 : 0 }
        }
        if types.contains(.instant) || types.contains(.sorcery) {
            modes.removeAll { $0.isEmpty }
            if modes.isEmpty && counter == nil {
                support = .none
            } else if unknown > 0 {
                support = .partial
            }
        } else if unknown > 0 {
            let plays = isCreature || isLand || !mana.isEmpty || known > 0
            support = plays ? .partial : .none
        }
        hasStatics = !anthems.isEmpty || scaling != nil || attach != nil || namedScaling != nil || !combatRules.isEmpty
        isEngine = !anthems.isEmpty || !watches.isEmpty || [TriggerEvent.creatureEnters, .artifactEnters, .enchantmentEnters, .cast].contains { triggers[$0] != nil }
        let abilities = triggers.count + watches.count + activated.count + (chapters.isEmpty ? 0 : 1)
        value = 0.8 * Double(abilities) + Double(mana.count) + (anthems.isEmpty ? 0 : 2) + Double(extraLands) + (combatKeywords.isEmpty ? 0 : 2)
    }

    /// Zkrácené jméno legendy (CR 201.5c): část před „ the “ nebo „ of “ („Daxos of Meletis“ → „daxos“). Část před čárkou
    /// řeší už čtení jména výš; jednoslovná nebo krátká jména (pod 4 znaky) se nezkracují.
    static func legendShortName(_ name: String) -> String? {
        let lower = name.lowercased()
        guard !lower.contains(","), !lower.hasPrefix("the ") else { return nil }
        let ranges = [" the ", " of "].compactMap { lower.range(of: $0) }
        guard let cut = ranges.min(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
        let short = String(lower[..<cut.lowerBound])
        return short.count > 3 ? short : nil
    }

    private static func printedCardTypes(in words: String) -> CardTypes {
        let types: [(String, CardTypes)] = [
            ("Land", .land), ("Creature", .creature), ("Artifact", .artifact), ("Enchantment", .enchantment),
            ("Planeswalker", .planeswalker), ("Instant", .instant), ("Sorcery", .sorcery), ("Battle", .battle),
            ("Kindred", .kindred), ("Tribal", .kindred),
        ]
        return types.reduce(into: CardTypes()) { result, pair in
            if containsWord(words, pair.0) { result.insert(pair.1) }
        }
    }

    private init(name: String) {
        self.name = name
    }

    /// Model emblému (CR 114.3: jen schopnosti); `nil`, když engine některé jeho větě nerozumí.
    static func emblem(_ text: String) -> EngineCard? {
        let model = EngineCard(CardPrinting(json: [
            "id": .string("emblem"), "name": .string("Emblém"), "typeLine": .string("Emblem"), "manaCost": .string(""),
            "oracleText": .string(text), "colorIdentity": .array([]), "keywords": .array([]),
        ]), scripts: false)
        return model.unread.isEmpty && (!model.anthems.isEmpty || !model.triggers.isEmpty || !model.watches.isEmpty) ? model : nil
    }

    /// Karta lícem dolů (CR 708.2): bezbarvá bezejmenná bytost 2/2 bez schopností; disguise a cloak s ward {2}.
    static func faceDown(ward: Bool) -> EngineCard {
        var card = EngineCard(name: "Karta lícem dolů")
        card.types = .creature
        card.power = 2
        card.toughness = 2
        if ward { card.ward = .mana(2) }
        return card
    }

    /// Žeton bytosti.
    static func token(power: Int, toughness: Int, keywords: Abilities, subtype: String) -> EngineCard {
        var card = EngineCard(name: subtype.isEmpty ? "Token" : subtype)
        card.types = .creature
        card.power = power
        card.toughness = toughness
        card.keywords = keywords
        card.subtypes = subtype.split(separator: " ").map(String.init)
        return card
    }

    /// Přečte jeden odstavec. `false` = engine mu nerozumí.
    mutating func read(_ paragraph: String, bullets: [String]) -> Bool {
        // Dlouhé čtení je rozdělené na menší funkce: v Debug buildu by jeden obří rámec zásobníku při rekurzi
        // (emblém, odrážky) přetekl zásobník vlákna na pozadí (512 kB).
        var text = paragraph
        if readCombatKeywords(paragraph) { return true }
        if readVehicle(paragraph) { return true }
        if readForgeCards(paragraph) { return true }
        if let result = readStage1(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage2(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage3(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage4(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage5(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage6(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage7(&text, paragraph: paragraph, bullets: bullets) { return result }
        return readStage8(&text, paragraph: paragraph, bullets: bullets)
    }
}
