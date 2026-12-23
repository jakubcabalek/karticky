import Foundation

// Čtení nahrazovacích a předcházecích efektů (CR 614–615) z Oracle textu. Čte se jen celá věta v přesném tvaru;
// cokoli navíc (podmínka, „this turn“, další věta) ji nechá nepřečtenou.

private enum ReplacementPatterns {
    /// „If a [red] source [you control] would deal [combat] damage to …, it deals double that damage … instead.“
    static let damage = Rx(
        #"^if (?:a|an) (?:(white|blue|black|red|green) )?(source|creature)( you control| an opponent controls)? would deal (combat |noncombat )?damage to (a permanent or player|a player or permanent|any target|an opponent or a permanent an opponent controls|an opponent|you or a permanent you control|you), (?:(?:it|that source) deals (double that damage|twice that much damage|that much damage plus (\d+))(?: to that (?:permanent or player|player or permanent|player|permanent))? instead|prevent (\d+|half) of that damage(?:, rounded up)?|prevent half that damage, rounded up)$"#
    )
    /// „Prevent all combat damage that would be dealt to ~“, „… to and dealt by ~“, „… to Spirits you control“.
    static let prevent = Rx(#"^prevent all (combat |noncombat )?damage that would be dealt to (~|you|(?:and dealt by ~)|[a-z\- ]+? you control)( and dealt by ~)?$"#)
    static let enterBonus = Rx(
        #"^(each other |each )?([a-z\- ]+?) you control( of the chosen type)? enters? with (an|one|two|three) additional (\+1/\+1|loyalty) counters? on (?:it|them)$"#
    )
    /// Statický bonus i pro cizí bytosti (vrstvy 6 a 7c): „creatures your opponents control get -1/-1“, „all creatures have
    /// flying“, „non-Elf creatures get -1/-1“, „creatures your opponents control lose flying and can't have or gain flying“.
    static let scopedAnthem = Rx(
        #"^(all |other |each other |each )?((?:[a-z\-]+ )*?)creatures( your opponents control| you don't control| you control)? (?:gets? ([+-])(\d+)/([+-])(\d+)(?: and have ([a-z ,]+?))?|have ([a-z ,]+?)|lose ([a-z ,]+?)(?: and can't have or gain [a-z ,]+?)?)$"#
    )
    static let enterTapped = Rx(#"^([a-z ]+?) enter tapped$"#)
    static let death = Rx(
        #"^if (?:a|an|another) ([a-z\- ]+?)( you control| an opponent controls)? would die, (?:exile it instead|instead exile (?:it|that card)(?: and (.+))?)$"#
    )
}

/// „non-human creature“ → filtr s vyloučeným podtypem; jinak `permanentFilter`.
private func replacementFilter(_ phrase: String) -> PermanentFilter? {
    var excluded: [String] = []
    let kept = phrase.split(separator: " ").compactMap { word -> String? in
        guard word.hasPrefix("non-") else { return String(word) }
        excluded.append(String(word.dropFirst(4)))
        return nil
    }
    guard var filter = permanentFilter(kept.joined(separator: " ")) else { return nil }
    filter.excludedSubtypes = excluded
    return filter
}

/// Schopnosti vyjmenované v textu, jen když engine zná všechny („flying and trample“); jinak `nil`.
private func knownKeywords(_ text: String) -> Abilities? {
    let words = text.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init).filter { $0 != "and" }
    let listed = Set(Abilities.names.flatMap { $0.0.split(separator: " ").map(String.init) })
    guard !words.isEmpty, words.allSatisfy(listed.contains) else { return nil }
    let keywords = Abilities.parse(text)
    return keywords.isEmpty ? nil : keywords
}

/// „non-Elf“, „nonartifact“, „white“, „Zombie“ před „creatures“ → filtr; `nil` = slovo, které filtr neumí.
private func creatureWords(_ phrase: String) -> PermanentFilter? {
    var filter = PermanentFilter(types: .creature)
    let typeWords: [String: CardTypes] = ["artifact": .artifact, "enchantment": .enchantment, "land": .land]
    let colors = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
    for word in phrase.split(separator: " ").map(String.init) {
        let negated = word.hasPrefix("non-") ? String(word.dropFirst(4)) : word.hasPrefix("non") ? String(word.dropFirst(3)) : nil
        if let negated {
            if let type = typeWords[negated] { filter.excludedTypes.insert(type) } else if negated.count > 2 { filter.excludedSubtypes.append(negated) } else { return nil }
        } else if let type = typeWords[word] {
            filter.types.insert(type)
        } else if let color = colors[word] {
            filter.colors |= color
        } else if word == "legendary" {
            filter.legendary = true
        } else if word.count > 2, !["tapped", "untapped", "attacking", "blocking", "colorless", "multicolored"].contains(word) {
            filter.subtypes.append(word)
        } else {
            return nil
        }
    }
    return filter
}

extension EngineCard {
    /// „Creatures your opponents control get -1/-1“ a spol.: statický bonus s jiným dosahem než vlastní bytosti.
    mutating func readScopedAnthem(_ text: String) -> Bool {
        guard let match = ReplacementPatterns.scopedAnthem.first(text) else { return false }
        var anthem = Anthem()
        switch match[3] {
        case " your opponents control", " you don't control": anthem.scope = .opponents
        case " you control": anthem.scope = .yours
        default:
            // „Creatures get …“ bez „all“ je jen část jiné věty („enchanted creatures get …“ se sem nedostane).
            guard !match[1].isEmpty || !match[2].isEmpty else { return false }
            anthem.scope = .all
        }
        anthem.othersOnly = match[1] == "other " || match[1] == "each other "
        guard let filter = creatureWords(match[2].trimmingCharacters(in: .whitespaces)) else { return false }
        if filter != PermanentFilter(types: .creature) { anthem.kind = filter }
        if !match[4].isEmpty {
            anthem.power = (Int(match[5]) ?? 0) * (match[4] == "-" ? -1 : 1)
            anthem.toughness = (Int(match[7]) ?? 0) * (match[6] == "-" ? -1 : 1)
            // Vlastní „+N/+N“ čte už lordí gramatika.
            if anthem.scope == .yours && anthem.power >= 0 && anthem.toughness >= 0 { return false }
            if !match[8].isEmpty {
                guard let keywords = knownKeywords(match[8]) else { return false }
                anthem.keywords = keywords
            }
        } else if !match[9].isEmpty {
            if anthem.scope == .yours { return false }
            guard let keywords = knownKeywords(match[9]) else { return false }
            anthem.keywords = keywords
        } else {
            guard let keywords = knownKeywords(match[10]) else { return false }
            anthem.removesKeywords = keywords
        }
        anthems.append(anthem)
        return true
    }

    /// Přečte nahrazovací efekt; `false` = věta není nahrazení v tvaru, který engine zná.
    mutating func readReplacement(_ paragraph: String) -> Bool {
        let text = paragraph.hasSuffix(".") ? String(paragraph.dropLast()) : paragraph
        if !text.contains("until end of turn"), readScopedAnthem(text) { return true }
        if let match = ReplacementPatterns.damage.first(text) {
            var replacement = DamageReplacement(change: .prevent)
            switch (match[2], match[3]) {
            case ("source", ""): replacement.source = .any
            case ("source", " you control"): replacement.source = .yours
            case ("source", " an opponent controls"): replacement.source = .opponents
            case ("creature", " you control"): replacement.source = .yourCreatures
            default: return false
            }
            if let color = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"][match[1]] {
                replacement.sourceColors = ManaBit.mask([color])
            }
            if !match[4].isEmpty { replacement.combat = match[4] == "combat " }
            switch match[5] {
            case "an opponent": replacement.target = .opponentPlayers
            case "an opponent or a permanent an opponent controls": replacement.target = .opponents
            case "you": replacement.target = .you
            case "you or a permanent you control": replacement.target = .youAndYours
            default: replacement.target = .any
            }
            if let plus = Int(match[7]) {
                replacement.change = .plus(plus)
            } else if !match[6].isEmpty {
                replacement.change = .double
            } else if let count = Int(match[8]) {
                replacement.change = .reduce(count)
            } else {
                replacement.change = .halve
            }
            damageReplacements.append(replacement)
            return true
        }
        if let match = ReplacementPatterns.prevent.first(text) {
            var replacement = DamageReplacement(change: .prevent)
            if !match[1].isEmpty { replacement.combat = match[1] == "combat " }
            // Fog Bank: „dealt to and dealt by ~“.
            let toAndBy = match[2] == "and dealt by ~"
            switch match[2] {
            case "~", "and dealt by ~": replacement.target = .this
            case "you": replacement.target = .you
            default:
                let phrase = String(match[2].dropLast(" you control".count))
                guard let filter = replacementFilter(phrase) else { return false }
                replacement.target = .yourPermanents(filter)
            }
            damageReplacements.append(replacement)
            if toAndBy || !match[3].isEmpty {
                guard match[2] == "~" || toAndBy else { return false }
                var dealt = replacement
                dealt.source = .this
                dealt.target = .any
                damageReplacements.append(dealt)
            }
            return true
        }
        if let match = ReplacementPatterns.enterBonus.first(text) {
            let counts = ["an": 1, "one": 1, "two": 2, "three": 3]
            guard var filter = replacementFilter(match[2]) else { return false }
            filter.other = match[1] == "each other "
            enterBonuses.append(EnterBonus(filter: filter, count: counts[match[4]] ?? 1, loyalty: match[5] == "loyalty", chosenType: !match[3].isEmpty))
            return true
        }
        if let match = ReplacementPatterns.enterTapped.first(text), !match[1].contains("your opponents control") {
            guard let filter = permanentFilter(match[1]), !(filter.types.isEmpty && filter.subtypes.isEmpty) else { return false }
            enterTapped.append((filter, .any))
            return true
        }
        if let match = ReplacementPatterns.death.first(text) {
            guard var filter = replacementFilter(match[1]) else { return false }
            if filter.types.isEmpty && filter.subtypes.isEmpty { filter.types = .creature }
            let whose: Watch.Whose = match[2] == " you control" ? .you : match[2] == " an opponent controls" ? .opponent : .any
            var effects: [Effect] = []
            if !match[3].isEmpty {
                effects = parseEffects(match[3] + ".")
                guard !effects.isEmpty else { return false }
            }
            deathReplacements.append(DeathReplacement(filter: filter, whose: whose, effects: effects))
            return true
        }
        return false
    }
}
