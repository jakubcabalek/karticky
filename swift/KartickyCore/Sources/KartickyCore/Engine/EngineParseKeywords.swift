import Foundation

// Schopnosti ze slovníku a věty, které na výsledek hry skoro nemají vliv.

/// Věty, které engine nehraje, ale na výsledek hry skoro nemají vliv (karta se kvůli nim nepočítá jako částečná).
func isHarmless(_ text: String) -> Bool {
    if themeHarmless(text) { return true }
    // Jen celé věty bez vlivu na hru: pravidla stavby balíčku a samotné zamíchání knihovny (pořadí engine nezná dopředu).
    let clauses = text.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).components(separatedBy: ". ")
    return clauses.allSatisfy { clause in
        Patterns.harmless.first(clause.trimmingCharacters(in: .whitespaces)) != nil
    }
}

/// Schopnosti ze slovníku, které engine umí (zbytek je jen jméno na kartě).
let playedKeywords: Set<String> = [
    "flying", "reach", "first strike", "double strike", "deathtouch", "lifelink", "trample", "vigilance", "haste",
    "menace", "defender", "indestructible", "hexproof", "shroud", "flash", "infect", "prowess", "persist", "undying", "exalted",
    "fear", "intimidate", "skulk", "shadow", "horsemanship", "wither",
]

/// Schopnosti, které hru mění málo nebo jen dávají možnost navíc (cycling, flashback …).
let minorKeywords = Set<String>(arrayLiteralWithDuplicates: [
    "cycling", "flashback", "kicker", "multikicker", "buyback", "ward", "protection", "foretell", "escape",
    "embalm", "eternalize", "unearth", "encore", "disturb", "plot", "adventure", "landcycling", "basic landcycling",
    "typecycling", "morph", "megamorph", "disguise", "bestow", "evoke", "overload", "entwine",
    "replicate", "retrace", "jump-start", "aftermath", "madness", "miracle", "suspend", "rebound", "convoke",
    "delve", "improvise", "affinity", "emerge", "spectacle", "surge", "prowl", "dash", "blitz", "mutate",
    "reconfigure", "crew", "saddle", "station", "level up", "outlast", "monstrosity", "bloodthirst",
    "undying", "persist", "modular", "riot", "afterlife", "exalted", "battle cry", "melee", "myriad", "mentor",
    "training", "evolve", "renown", "partner", "partner with", "skulk", "fear", "intimidate",
    "shadow", "horsemanship", "flanking", "bushido", "rampage", "banding", "phasing", "cumulative upkeep",
    "echo", "fading", "vanishing", "storm", "cascade", "annihilator", "toxic", "wither", "prowess", "extort",
    "dredge", "transmute", "ninjutsu", "exploit", "devour", "changeling", "landwalk", "islandwalk", "swampwalk",
    "forestwalk", "mountainwalk", "plainswalk", "enlist", "ravenous", "backup", "bargain", "craft",
    "offspring", "impending", "gift", "freerunning", "squad", "casualty", "hideaway", "read ahead",
    "prototype", "unleash", "living weapon", "for mirrodin!", "totem armor", "umbra armor", "champion",
    "soulbond", "cipher", "fuse", "tribute", "inspired", "heroic", "constellation", "raid", "ferocious",
    "landfall", "magecraft", "alliance", "morbid", "threshold", "delirium", "metalcraft", "revolt", "domain",
    "start your engines!", "max speed", "exhaust", "harmonize", "mobilize", "flurry", "renew", "endure", "warp",
    "void", "double team", "demonstrate", "decayed", "cleave", "disturb", "daybound", "nightbound", "boast",
    "compleated", "more than meets the eye", "ascend", "assist", "jump-start", "mentor", "afflict", "eternalize",
    "aftermath", "improvise", "crew", "undaunted", "partner", "skulk", "ingest", "awaken", "devoid", "surge",
    "myriad", "menace", "prowess", "dethrone", "hidden agenda", "strive", "inspired", "tribute", "outlast",
    "spree", "saddle", "plot", "disguise",
    "celebration", "bargain", "backup", "corrupted", "toxic",
    "read ahead", "enlist", "unearth", "prototype", "kicker", "domain", "blitz",
    "casualty", "hideaway", "alliance", "compleated", "reconfigure", "ninjutsu",
    "channel", "training", "cleave", "exploit", "daybound", "disturb", "coven", "flashback", "ward", "magecraft", "foretell", "boast", "landfall", "kicker", "mutate",
    "companion", "cycling", "escape", "constellation", "adamant", "adventure", "afterlife", "riot", "spectacle", "addendum", "undergrowth",
    "convoke", "jump-start", "mentor", "kicker", "enrage", "raid",
    "eternalize", "afflict", "embalm", "aftermath", "cycling", "revolt", "improvise", "emerge", "escalate", "skulk", "madness", "delirium",
])

/// „red“, „white and from blue“, „black and from red“ → barvy; `nil` = něco jiného než barvy (everything, creatures …).
func protectionColorList(_ text: String) -> ManaMask? {
    let names = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
    var mask: ManaMask = 0
    for part in text.components(separatedBy: " and from ") {
        guard let color = names[part] else { return nil }
        mask |= color
    }
    return mask
}
