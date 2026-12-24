import Foundation

// Počty a síla podle počtu („for each creature you control“), hlasování a seslání z vrchu knihovny.

/// Síla podle počtu: „~'s power and toughness are each equal to the number of lands you control“,
/// „~'s power is equal to the number of artifacts you control“, „~ gets +1/+1 for each creature card in your graveyard“.
func readScaling(_ text: String) -> Scaling? {
    if let match = Patterns.scalingEach.first(text), let count = countPhrase(match[2]) {
        return Scaling(count: count, multiplier: match[1].isEmpty ? 1 : 2)
    }
    if let match = Patterns.scalingPower.first(text), let count = countPhrase(match[1]) {
        return Scaling(count: count, toughness: text.contains("toughness is equal to that number"))
    }
    if let match = Patterns.scalingBonus.first(text), let count = countPhrase(match[3]) {
        let power = Int(match[1]) ?? 0
        let toughness = Int(match[2]) ?? 0
        guard power == toughness || power == 0 || toughness == 0, power + toughness > 0 else { return nil }
        return Scaling(count: count, multiplier: max(power, toughness), power: power > 0, toughness: toughness > 0)
    }
    return nil
}

/// Jednotné číslo podtypu („elves“ → „elf“, „faeries“ → „faerie“).
func singular(_ word: String) -> String {
    let irregular = ["elves": "elf", "dwarves": "dwarf", "wolves": "wolf", "faeries": "faerie", "zombies": "zombie", "mice": "mouse"]
    if let base = irregular[word] { return base }
    // „Plains“, „fungus“, „Octopus“, „Mongoose“…: tvar je stejný v jednotném čísle.
    if word == "plains" || word.hasSuffix("us") || word.hasSuffix("ss") { return word }
    if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
    return word.hasSuffix("s") ? String(word.dropLast()) : word
}

/// „lands you control“, „cards in your hand“, „creature card in your graveyard“, „elves you control“ …
func countPhrase(_ phrase: String) -> Count? {
    let text = phrase.trimmingCharacters(in: .whitespaces)
    switch text {
    case "lands you control", "land you control": return .lands
    case "cards in your hand", "card in your hand": return .hand
    case "creatures you control", "creature you control", "other creatures you control", "other creature you control": return .creatures
    case "creatures in your party", "creature in your party": return .party
    case "artifacts you control", "artifact you control": return .artifacts
    case "enchantments you control", "enchantment you control": return .enchantments
    case "your life total": return .life
    case "color among permanents you control": return .colorsAmongPermanents
    case "land you control and each land card in your graveyard": return .landsAndLandCardsInGraveyard
    case "land cards in your graveyard", "land card in your graveyard": return .landCardsInGraveyard
    case "auras you control", "aura you control": return .auras
    case "cards in your opponents' graveyards", "card in your opponents' graveyards": return .opponentGraveyards
    case "card types among cards in your opponents' graveyards": return .graveyardTypes(opponentsOnly: true)
    case "card types among cards in all graveyards": return .graveyardTypes(opponentsOnly: false)
    case "creature cards in your graveyard", "creature card in your graveyard":
        return .graveyard(creaturesOnly: true, spellsOnly: false, all: false)
    case "creature cards in all graveyards", "creature card in all graveyards":
        return .graveyard(creaturesOnly: true, spellsOnly: false, all: true)
    case "cards in your graveyard", "card in your graveyard": return .graveyard(creaturesOnly: false, spellsOnly: false, all: false)
    case "cards in all graveyards", "card in all graveyards": return .graveyard(creaturesOnly: false, spellsOnly: false, all: true)
    case "instant and sorcery cards in your graveyard", "instant and/or sorcery card in your graveyard", "instant and/or sorcery cards in your graveyard":
        return .graveyard(creaturesOnly: false, spellsOnly: true, all: false)
    default: break
    }
    let words = text.split(separator: " ").map(String.init)
    if words.count == 3, words[1] == "you", words[2] == "control" {
        let kind = singular(words[0])
        if ["forest", "island", "swamp", "mountain", "plain"].contains(kind) { return .landType(kind == "plain" ? "plains" : kind) }
        if !["permanent", "token", "card", "spell", "counter"].contains(kind) { return .subtype(kind) }
    }
    return queueCountPhrase(text)
}

/// Hlasování: will of the council a council's dilemma se dvěma možnostmi, Council's Judgment.
func readVote(_ text: String) -> Effect? {
    if text.contains("each player votes for a nonland permanent you don't control"), text.contains("exile each permanent with the most votes") {
        return .voteExile
    }
    if text.contains("secretly") { return nil }
    if let match = Patterns.voteWill.first(text) {
        let options = [parseEffects(match[3]), parseEffects(match[4])]
        guard options.allSatisfy({ !$0.isEmpty }) else { return nil }
        return .vote(Vote(labels: [match[1], match[2]], options: options))
    }
    if let match = Patterns.voteDilemma.first(text) {
        let options = [parseEffects(match[3]), parseEffects(match[4])]
        guard options.contains(where: { !$0.isEmpty }) else { return nil }
        return .vote(Vote(labels: [match[1], match[2]], options: options, dilemma: true))
    }
    return nil
}

/// „Instant and sorcery“, „artifact spells and colorless“, „cleric, rogue, warrior, and wizard“: typy a podtypy kouzel z vršku knihovny.
func topCast(_ kinds: String, minPower: String) -> TopCast? {
    var top = TopCast()
    top.minPower = Int(minPower)
    let words = kinds.replacingOccurrences(of: " spells", with: "").replacingOccurrences(of: ",", with: " ")
        .split(separator: " ").map(String.init).filter { $0 != "and" && $0 != "or" }
    for word in words {
        if word.hasPrefix("non") { return nil }
        let types = ["aura", "equipment"].contains(word) ? [] : cardTypes(word)
        if !types.isEmpty {
            top.types.formUnion(types)
        } else if word == "colorless" {
            top.colorless = true
        } else if ["white", "blue", "black", "red", "green", "legendary", "chosen", "type", "of", "the", "historic"].contains(word) {
            return nil
        } else {
            top.subtypes.append(word)
        }
    }
    return top
}
