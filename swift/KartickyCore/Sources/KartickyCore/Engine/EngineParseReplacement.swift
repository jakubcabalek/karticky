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

extension EngineCard {
    /// Přečte nahrazovací efekt; `false` = věta není nahrazení v tvaru, který engine zná.
    mutating func readReplacement(_ paragraph: String) -> Bool {
        let text = paragraph.hasSuffix(".") ? String(paragraph.dropLast()) : paragraph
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
