import Foundation

// Karta připravená pro rozbor střetu dvou karet (CardInteraction.swift): jen to, na čem střet záleží.

enum InteractionOwner { case mine, theirs }

struct InteractionCard {
    let owner: InteractionOwner
    let name: String
    let typeLine: String
    let types: Set<String>
    /// Oracle text malými písmeny, jméno karty jako „~“, bez textu v závorkách.
    let text: String
    let keywords: Set<String>
    let power: Int?
    let toughness: Int?
    let powerText: String?
    let toughnessText: String?
    let colors: Set<String>
    let manaValue: Int?

    init(_ card: CardPrinting, owner: InteractionOwner) {
        self.owner = owner
        name = card.name
        typeLine = card.typeLine
        let front = (card.typeLine.components(separatedBy: " // ").first ?? card.typeLine)
        let main = front.components(separatedBy: " — ").first ?? front
        types = Set(main.lowercased().split(separator: " ").map(String.init))
        text = normalizedOracle(card.oracleText ?? "", name: card.name)
        var words = Set(card.keywords.map { $0.lowercased() })
        for line in text.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }
            for part in parts {
                if let known = knownKeywords.first(where: { part == $0 || part.hasPrefix($0 + " ") }) { words.insert(known) }
            }
        }
        // Stejný účinek jinými slovy: „~ can't be the target of spells or abilities your opponents control“ = hexproof,
        // „creatures you control have hexproof“ platí i pro kartu samotnou.
        let selfText = text
        if firstGroups("~ can't be the target of spells or abilities your opponents control", in: selfText) != nil {
            words.insert("hexproof")
        } else if firstGroups("~ can't be the target of spells or abilities", in: selfText) != nil {
            words.insert("shroud")
        }
        let ownTypes = types
        for line in selfText.components(separatedBy: "\n") {
            guard let groups = firstGroups("^(creatures|permanents|artifacts|enchantments|lands) you control (?:have|gain) ([a-z, ]+)", in: line)
            else { continue }
            let kind = String(groups[1].dropLast())
            guard kind == "permanent" ? !ownTypes.contains("instant") && !ownTypes.contains("sorcery") : ownTypes.contains(kind) else { continue }
            for known in knownKeywords where groups[2].contains(known) { words.insert(known) }
        }
        keywords = words
        powerText = card.power
        toughnessText = card.toughness
        power = card.power.flatMap { Int($0) }
        toughness = card.toughness.flatMap { Int($0) }
        colors = Set(card.colors)
        manaValue = card.cmc.map { Int($0) }
    }

    var label: String { owner == .mine ? "tvoje karta \(name)" : "soupeřova karta \(name)" }
    var labelCapitalized: String { owner == .mine ? "Tvoje karta \(name)" : "Soupeřova karta \(name)" }

    func has(_ keyword: String) -> Bool { keywords.contains(keyword) }
    func says(_ pattern: String) -> Bool { firstGroups(pattern, in: text) != nil }

    var isCreature: Bool { types.contains("creature") }
    var isLand: Bool { types.contains("land") }
    var isInstantOrSorcery: Bool { types.contains("instant") || types.contains("sorcery") }
    var isPermanent: Bool { !isInstantOrSorcery }
    var isInstantSpeed: Bool { types.contains("instant") || has("flash") }
    var isLegendary: Bool { typeLine.lowercased().contains("legendary") }

    var diesTrigger: Bool { says("(when|whenever) ~ (dies|is put into a graveyard from the battlefield)") }
    var entersTrigger: Bool { says("(when|whenever) ~ enters") }
    var castTrigger: Bool { says("when you cast (~|this spell)") }
    var regenerates: Bool { says("regenerate ~") }
    var cantBeCountered: Bool { says("(~|this spell) can't be countered") }
    /// „Spells and abilities your opponents control can't cause you to sacrifice permanents“ (Sigarda, Host of Herons).
    var refusesOpponentSacrifice: Bool {
        says("your opponents control can't cause you to sacrifice") || says("~ can't be sacrificed")
    }
    /// „You can't lose the game“ (Platinum Angel).
    var cantLose: Bool { says("you can't lose the game") }
    /// „Your opponents can't win the game“.
    var opponentsCantWin: Bool { says("your opponents can't win the game") }
    /// „Your opponents can't cast spells during your turn“ (Grand Abolisher, Dosan …).
    var silencesOpponentsOnOwnTurn: Bool { says("during your turn, your opponents can't cast spells|your opponents can't cast spells[^.]*during your turn") }
    /// „Your opponents can't search libraries“ / „players can't search libraries“.
    var stopsSearch: Bool { says("(your opponents|players) can't search libraries") }
    /// „Prevent all damage that would be dealt to ~“.
    var preventsDamageToSelf: Bool { says("prevent all (combat )?damage that would be dealt to ~|damage that would be dealt to ~ is prevented") }
    var winsOrMakesLose: Bool { says("you win the game|(target player|that player|each opponent|target opponent) loses the game") }
    var searchesLibrary: Bool { says("search (your|target player's|their|its owner's) library") }
    var hasTriggers: Bool { says("(^|\\n)(when|whenever|at the beginning)") }
    var hasReplacement: Bool { says(" instead|enters with|as ~ enters|enters tapped") }

    /// Aktivované schopnosti mimo manové („{T}: Add {G}.“ se nepočítá).
    var activatedAbilities: [String] {
        text.components(separatedBy: "\n").filter { line in
            guard let colon = line.range(of: ": ") else { return false }
            let cost = line[..<colon.lowerBound]
            guard !cost.contains("—"), !cost.contains(" when"), !cost.hasPrefix("when"), !cost.hasPrefix("whenever") else { return false }
            let effect = line[colon.upperBound...]
            return !effect.hasPrefix("add {") && !effect.hasPrefix("add one mana")
        }
    }

    /// Stálé efekty, které mění jiné objekty (síla, schopnosti, typy).
    var changesOthers: Bool {
        text.components(separatedBy: "\n").contains { line in
            guard !line.hasPrefix("when"), !line.hasPrefix("at the beginning"), !line.contains(": ") else { return false }
            return firstGroups(
                "(creatures|permanents|lands|artifacts|enchanted creature|equipped creature|each creature)[^.]*\\b(get|gets|have|has|gain|lose|loses|are|is)\\b",
                in: line
            ) != nil || line.contains("lose all abilities")
        }
    }

    var usesGraveyard: Bool {
        let graveyardKeywords = ["flashback", "unearth", "escape", "embalm", "eternalize", "disturb", "jump-start", "retrace",
                                 "aftermath", "encore", "scavenge", "dredge", "undying", "persist"]
        return graveyardKeywords.contains { has($0) } || says("from your graveyard")
    }

    /// „protection from red and from white“ → ["red", "white"].
    var protections: [String] {
        guard let groups = firstGroups("protection from ([a-z ,]+)", in: text) else { return [] }
        return groups[1]
            .replacingOccurrences(of: " and from ", with: ",")
            .replacingOccurrences(of: ", and ", with: ",")
            .replacingOccurrences(of: " and ", with: ",")
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "from ", with: "") }
            .filter { !$0.isEmpty }
    }

    var hexproofFrom: String? { firstGroups("hexproof from ([a-z]+)", in: text)?[1] }

    var wardCost: String? {
        guard has("ward") else { return nil }
        if let groups = firstGroups("ward[ —–-]*((\\{[^}]+\\})+)", in: text) { return groups[1].uppercased() }
        if let groups = firstGroups("ward—([^\\n.]+)", in: text) { return groups[1] }
        return ""
    }

    /// Chrání ochrana této karty před zdrojem `source`?
    func isProtected(from source: InteractionCard) -> Bool {
        protections.contains { quality in
            switch quality {
            case "everything": return true
            case "all colors", "each color": return !source.colors.isEmpty
            case "monocolored": return source.colors.count == 1
            case "multicolored": return source.colors.count > 1
            case "colorless": return source.colors.isEmpty
            default:
                if let color = interactionColorCodes[quality] { return source.colors.contains(color) }
                let singular = quality.hasSuffix("s") ? String(quality.dropLast()) : quality
                return source.types.contains(singular)
            }
        }
    }

    func describesPT() -> String {
        guard let powerText, let toughnessText else { return name }
        return "\(name) (\(powerText)/\(toughnessText))"
    }
}

private let knownKeywords = [
    "flying", "reach", "deathtouch", "lifelink", "first strike", "double strike", "trample", "vigilance", "haste",
    "hexproof", "shroud", "indestructible", "menace", "defender", "flash", "ward", "protection", "infect", "wither",
    "split second", "undying", "persist", "fear", "intimidate", "shadow"
]

let interactionColorCodes = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"]

/// Oracle text pro rozbor: malá písmena, jméno karty (i krátké jméno legendy) a „this creature“ jako „~“,
/// bez připomínek v závorkách.
func normalizedOracle(_ oracle: String, name: String) -> String {
    var result = oracle.replacingOccurrences(of: "’", with: "'")
    for face in name.components(separatedBy: " // ") where !face.isEmpty {
        result = result.replacingOccurrences(of: face, with: "~")
        if let comma = face.firstIndex(of: ","), face.distance(from: face.startIndex, to: comma) > 2 {
            result = result.replacingOccurrences(of: String(face[..<comma]), with: "~")
        }
    }
    result = result.lowercased()
    result = replacingPattern("\\([^)]*\\)", in: result, with: "")
    result = replacingPattern(
        "\\bthis (creature|spell|permanent|artifact|enchantment|land|planeswalker|card|battle|vehicle|equipment|aura)\\b",
        in: result, with: "~"
    )
    return result
        .components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .joined(separator: "\n")
}
