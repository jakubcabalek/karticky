import Foundation

// Na co věta míří: filtry permanentů, karet ve hřbitově a kouzel.

let colorWords: Set<String> = ["white", "blue", "black", "red", "green", "colorless", "and", "artifact", "enchantment", "legendary", "snow"]

/// Typy permanentů, na které věta míří („artifact or enchantment“, „nonland permanent“).
func permFilter(_ text: String) -> PermFilter? {
    var types: CardTypes = []
    if text.contains("permanent") {
        types = .permanents
        if text.contains("nonland") { types.remove(.land) }
        if text.contains("noncreature") { types.remove(.creature) }
        if text.contains("nonartifact") { types.remove(.artifact) }
    } else {
        if text.contains("creature") && !text.contains("noncreature") { types.insert(.creature) }
        if text.contains("artifact") || text.contains("equipment") || text.contains("vehicle") { types.insert(.artifact) }
        if text.contains("enchantment") || text.contains("aura") { types.insert(.enchantment) }
        if text.contains("planeswalker") { types.insert(.planeswalker) }
        if containsWord(text, "land") || containsWord(text, "lands") { types.insert(.land) }
        if text.contains("battle") && !text.contains("battlefield") { types.insert(.battle) }
    }
    guard !types.isEmpty else { return nil }
    var filter = PermFilter(types: types)
    if text.contains("with no counters on it") { filter.noCounters = true }
    // Každé slovo musí engine znát: neznámé omezení („non-Vampire“ bez podpory, „that was dealt damage“) se nesmí ztratit.
    let colorBits: [String: ManaMask] = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
    var rest = text
    for phrase in ["an opponent controls", "your opponents control", "you don't control", "you control", "target player controls",
                   "target opponent controls", "with no counters on it", "with mana value", "or less", "or greater", "with power", "without flying", "with flying"] {
        rest = rest.replacingOccurrences(of: phrase, with: " ")
    }
    let known: Set<String> = [
        "target", "targets", "creature", "creatures", "permanent", "permanents", "artifact", "artifacts", "enchantment", "enchantments",
        "land", "lands", "planeswalker", "planeswalkers", "battle", "battles", "equipment", "aura", "auras", "vehicle", "vehicles",
        "a", "an", "one", "two", "three", "up", "to", "each", "all", "other", "another", "or", "and", "and/or", "tapped",
        "attacking", "blocking", "nonland", "noncreature", "nonartifact", "nonenchantment", "nonplaneswalker", "x", "of", "the",
        "nonlegendary", "legendary", "nontoken", "token", "tokens", "untapped", "nonbasic", "multicolored", "monocolored",
    ]
    for raw in rest.split(whereSeparator: { $0 == " " || $0 == "," }) {
        let word = String(raw)
        if known.contains(word) || Int(word) != nil { continue }
        if let bit = colorBits[word] { filter.colors |= bit; continue }
        if word.hasPrefix("non"), let bit = colorBits[String(word.dropFirst(3))] { filter.excludedColors |= bit; continue }
        if word.hasPrefix("non-") { filter.excludedSubtypes.append(String(word.dropFirst(4))); continue }
        return nil
    }
    if !text.contains("permanent") {
        if text.contains("nonartifact") { filter.excludedTypes.insert(.artifact) }
        if text.contains("nonenchantment") { filter.excludedTypes.insert(.enchantment) }
    }
    if text.contains("untapped") { return nil }
    filter.nonlegendary = text.contains("nonlegendary")
    filter.legendaryOnly = containsWord(text, "legendary")
    filter.nontoken = text.contains("nontoken")
    filter.nonbasic = text.contains("nonbasic")
    filter.multicolored = text.contains("multicolored")
    filter.monocolored = text.contains("monocolored")
    filter.tokenOnly = containsWord(text, "token") || containsWord(text, "tokens")
    filter.flyingOnly = text.contains("with flying")
    filter.noFlying = text.contains("without flying")
    filter.tappedOnly = containsWord(text, "tapped") || text.contains("attacking") || text.contains("blocking")
    if let match = Patterns.power.first(text), let value = Int(match[1]) {
        if match[2] == "greater" { filter.minPower = value } else { filter.maxPower = value }
    }
    if let match = Patterns.manaValue.first(text) { filter.maxValue = Int(match[1]) }
    return filter
}

/// Typy karet v knihovně nebo hřbitově („creature card“, „instant or sorcery card“; „card“ = jakákoli).
/// Karta ve hřbitově podle popisu („creature“, „goblin“, „noncreature, nonland permanent“, „basic land“) a omezení
/// za „with“ („mana value 3 or less“, „power 2 or less“, „flying“). `nil` = popis obsahuje něco, co výběr neověří.
/// Vrací typ karty (prázdný = jakákoli) a filtr na zbytek (`nil` = bez dalšího omezení).
func graveyardFilter(_ phrase: String, with clause: String) -> (CardTypes, PermanentFilter?)? {
    let typeWords: [String: CardTypes] = [
        "creature": .creature, "artifact": .artifact, "enchantment": .enchantment, "planeswalker": .planeswalker,
        "instant": .instant, "sorcery": .sorcery, "land": .land, "permanent": .permanents,
    ]
    let excluded: [String: CardTypes] = [
        "noncreature": .creature, "nonland": .land, "nonartifact": .artifact, "nonenchantment": .enchantment,
    ]
    var types: CardTypes = []
    var filter = PermanentFilter()
    var restricted = false
    let words = phrase.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
    let any = words.contains("or") || words.contains("and/or")
    for word in words where word != "or" && word != "and/or" {
        if let type = typeWords[word] {
            types.formUnion(type)
        } else if let type = excluded[word] {
            filter.excludedTypes.formUnion(type)
        } else if word == "legendary" {
            filter.legendary = true
        } else if word == "nonlegendary" {
            filter.nonlegendary = true
        } else if word == "basic" {
            filter.basic = true
        } else if let color = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"][word] {
            filter.colors |= ManaBit.mask([color])
        } else if word.hasPrefix("non-"), word.count > 5, word.dropFirst(4).allSatisfy(\.isLetter) {
            filter.excludedSubtypes.append(String(word.dropFirst(4)))
        } else if word.count > 2, word.allSatisfy(\.isLetter), !word.hasPrefix("non"), !graveyardAdjectives.contains(word) {
            filter.subtypes.append(word)
        } else {
            return nil
        }
        if typeWords[word] == nil { restricted = true }
    }
    // „X or Y“ s dalším omezením („artifact or non-aura enchantment“) by platilo jen pro část: takový popis nečteme.
    if any && (filter.legendary || filter.nonlegendary || filter.basic || filter.colors != 0 || !filter.excludedTypes.isEmpty
        || !filter.excludedSubtypes.isEmpty) {
        return nil
    }
    // Podtyp spolu s typem bez „or“ („dragon creature“) musí platit obojí; víc podtypů bez „or“ nečteme.
    if !any && filter.subtypes.count > 1 { return nil }
    filter.any = any
    let with = clause.trimmingCharacters(in: .whitespaces)
    if !with.isEmpty {
        restricted = true
        if let match = Patterns.graveyardMaxValue.first(with) {
            filter.maxValue = Int(match[1])
        } else if let match = Patterns.graveyardMaxPower.first(with) {
            filter.maxPower = Int(match[1])
        } else {
            let keywords = Abilities.parse(String(with.dropFirst("with ".count)))
            guard with.hasPrefix("with "), !keywords.isEmpty, Abilities.names.contains(where: { with == "with " + $0.0 }) else { return nil }
            filter.keywords = keywords
        }
    }
    // S „or“ mezi typem a podtypem („creature or vehicle“) rozhoduje filtr; typ karty se pak nezužuje.
    if any && !filter.subtypes.isEmpty {
        filter.types = types
        return ([], filter)
    }
    return (types, restricted ? filter : nil)
}

/// Slova v popisu karty ve hřbitově, která nejsou podtyp a výběr je neověří.
private let graveyardAdjectives: Set<String> = [
    "card", "cards", "colorless", "multicolored", "monocolored", "snow", "historic",
    "token", "other", "another", "target", "your", "the", "and", "with", "that", "named", "chosen", "type",
]

func cardTypes(_ text: String) -> CardTypes {
    var types: CardTypes = []
    if text.contains("permanent") { types.formUnion(.permanents) }
    if text.contains("creature") { types.insert(.creature) }
    if text.contains("artifact") || text.contains("equipment") { types.insert(.artifact) }
    if text.contains("enchantment") || text.contains("aura") { types.insert(.enchantment) }
    if text.contains("planeswalker") { types.insert(.planeswalker) }
    if text.contains("instant") { types.insert(.instant) }
    if text.contains("sorcery") { types.insert(.sorcery) }
    if containsWord(text, "land") { types.insert(.land) }
    return types
}

func mine(_ text: String) -> Bool {
    text.contains("you control") && !text.contains("you don't control")
}

func oneSided(_ text: String) -> Bool {
    text.contains("you don't control") || text.contains("opponents control") || text.contains("opponent controls")
}

/// „creature“, „nontoken creatures“, „artifact or creature“, „knight“, „creature token“ … → filtr; `nil` = neznámé slovo.
func permanentFilter(_ phrase: String) -> PermanentFilter? {
    var filter = PermanentFilter()
    let typeWords: [String: CardTypes] = [
        "creature": .creature, "artifact": .artifact, "enchantment": .enchantment, "land": .land, "planeswalker": .planeswalker,
    ]
    var phrase = phrase
    // „1/1 creature“: přesná síla a odolnost (CR 208).
    if let range = phrase.range(of: #"^\d+/\d+ "#, options: .regularExpression) {
        let numbers = phrase[range].dropLast().split(separator: "/").compactMap { Int($0) }
        filter.exactPower = numbers.first
        filter.exactToughness = numbers.last
        phrase = String(phrase[range.upperBound...])
    }
    // „creature with flying“: schopnost permanentu (CR 702); jiné „with …“ (síla, žetony) tady nečteme.
    if let range = phrase.range(of: #" with ([a-z ]+)$"#, options: .regularExpression) {
        let keywords = Abilities.parse(String(phrase[range].dropFirst(" with ".count)))
        guard !keywords.isEmpty else { return nil }
        filter.keywords = keywords
        phrase.removeSubrange(range)
    }
    let words = phrase.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
    // Slova, která nejsou podtyp: věta je složitější, než filtr umí.
    let notSubtypes: Set<String> = [
        "with", "without", "that", "you", "control", "controls", "of", "the", "card", "cards", "spell", "spells", "your", "other",
        "another", "each", "from", "this", "turn", "power", "toughness", "counter", "counters", "mana", "value", "greater", "less",
        "named", "chosen", "type", "among", "its", "their", "has", "have", "are", "is", "not", "one", "two", "three", "more",
        "transformed", "basic", "face-down", "double-faced", "unspent", "all", "any", "in", "on", "attached", "to", "it", "him", "her",
    ]
    if words.contains(where: { notSubtypes.contains($0) || ($0.hasPrefix("non") && !["nontoken", "nonland", "noncreature"].contains($0)) }) {
        return nil
    }
    filter.any = words.contains("or") || words.contains("and") || words.contains("and/or")
    for raw in words where !["or", "and", "and/or"].contains(raw) {
        let word = raw == "creatures" || raw == "artifacts" || raw == "enchantments" || raw == "lands" || raw == "planeswalkers"
            || raw == "permanents" || raw == "tokens" ? String(raw.dropLast()) : raw
        if let type = typeWords[word] {
            filter.types.insert(type)
        } else if word == "permanent" {
            continue
        } else if word == "nontoken" {
            filter.nontoken = true
        } else if word == "legendary" {
            filter.legendary = true
        } else if word == "historic" {
            filter.historic = true
        } else if word == "token" {
            filter.tokenOnly = true
        } else if let color = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"][word] {
            filter.colors |= ManaBit.mask([color])
        } else if word.count > 2, word.allSatisfy({ $0.isLetter || $0 == "-" }),
                  !["white", "blue", "black", "red", "green", "colorless", "legendary", "nonland", "noncreature", "snow", "multicolored",
                    "monocolored", "attacking", "blocking", "tapped", "untapped", "historic", "modified", "outlaw", "equipped", "enchanted"].contains(word) {
            filter.subtypes.append(singular(raw))
        } else {
            return nil
        }
    }
    // Víc podtypů bez „or“ dává smysl jen u jedné bytosti („elf warrior“); víc než dva je spíš nepochopená věta.
    if filter.subtypes.count > 2 && !filter.any { return nil }
    return filter
}

/// „white“, „aura, equipment, or vehicle“, „multicolored“, „historic“, „instant or sorcery“, „cat“ … → filtr kouzla.
func spellFilter(_ phrase: String) -> SpellFilter? {
    var filter = SpellFilter()
    let colorLetters: [String: ManaMask] = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
    let typeWords: [String: CardTypes] = [
        "creature": .creature, "artifact": .artifact, "enchantment": .enchantment, "instant": .instant, "sorcery": .sorcery,
        "planeswalker": .planeswalker, "land": .land, "battle": .battle,
        "permanent": [.creature, .artifact, .enchantment, .planeswalker, .land, .battle],
    ]
    let all = phrase.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
    filter.any = all.contains("or") || all.contains("and/or") || phrase.contains(",")
    let words = all.filter { !["or", "and", "and/or", "a", "an"].contains($0) }
    guard !words.isEmpty else { return nil }
    for word in words {
        if let color = colorLetters[word] {
            filter.colors |= color
        } else if let type = typeWords[word] {
            filter.types.formUnion(type)
        } else if word.hasPrefix("non"), let type = typeWords[String(word.dropFirst(3))] {
            filter.except.formUnion(type)
        } else if word == "multicolored" {
            filter.multicolored = true
        } else if word == "colorless" {
            filter.colorless = true
        } else if word == "historic" {
            filter.historic = true
        } else if word.count > 2, word.allSatisfy({ $0.isLetter || $0 == "-" }),
                  !["spell", "spells", "first", "second", "each", "turn", "with", "that", "your", "from", "this", "mana", "value",
                    "kicked", "legendary", "modified", "target", "targets"].contains(word) {
            filter.subtypes.append(singular(word))
        } else {
            return nil
        }
    }
    return filter
}
