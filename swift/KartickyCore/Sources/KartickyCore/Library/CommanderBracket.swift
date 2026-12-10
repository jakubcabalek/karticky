import Foundation

// Hodnocení balíčku podle Commander Brackets (Wizards of the Coast, beta). Stav: aktualizace
// 21. 10. 2025 (brackety popsané očekávaným průběhem hry, tutory bez omezení, Bracket 2 už není
// „úroveň preconů“) a 9. 2. 2026 (Farewell a Biorhythm mezi Game Changery). Oznámení o zakázaných
// kartách v roce 2026 (březen, květen, srpen, říjen, listopad) Commander neměnila. Pět úrovní:
//  1 Exhibition – téma před silou, žádné Game Changery, ničení zemí ani záměrné kombinace; hry 9+ tahů.
//  2 Core       – žádné Game Changery, ničení zemí ani záměrné kombinace dvou karet; extra tahy jen
//                 málo a ne opakovaně za sebou; hry 8+ tahů.
//  3 Upgraded   – nejvýš 3 Game Changery, žádné ničení zemí, kombinace dvou karet ne v brzké fázi
//                 hry, extra tahy jen málo; hry 6+ tahů.
//  4 Optimized  – bez omezení kromě zakázaných karet; 4+ tahů.
//  5 cEDH       – jako 4, ale stavěné na soutěžní metu (z karet samotných se poznat nedá).
// Brackety jsou vodítko pro domluvu před hrou, rozhoduje záměr balíčku; precon nemá bracket automaticky.
// Z karet jde poznat jen to, co pravidla vyjmenovávají; Bracket 1 je hlavně o tématu balíčku,
// takže z karet vychází nejníž 2 a 1 si hráč zvolí sám. Co pravidla říkají jen slovy („málo“, „brzy“),
// appka odhaduje: extra tahy 3+ karet = Bracket 3, 5+ = 4; brzká kombinace = obě karty dohromady do 5 many.

/// Game Changery (53 karet, stav po aktualizaci 9. 2. 2026). Anglická jména podle Oracle.
public let gameChangers: Set<String> = [
    // Bílá
    "Drannith Magistrate", "Enlightened Tutor", "Farewell", "Humility", "Serra's Sanctum", "Smothering Tithe",
    "Teferi's Protection",
    // Modrá
    "Consecrated Sphinx", "Cyclonic Rift", "Fierce Guardianship", "Force of Will", "Gifts Ungiven", "Intuition",
    "Mystical Tutor", "Narset, Parter of Veils", "Rhystic Study", "Thassa's Oracle",
    // Černá
    "Ad Nauseam", "Bolas's Citadel", "Braids, Cabal Minion", "Demonic Tutor", "Imperial Seal", "Necropotence",
    "Opposition Agent", "Orcish Bowmasters", "Tergrid, God of Fright", "Vampiric Tutor",
    // Červená
    "Gamble", "Jeska's Will", "Underworld Breach",
    // Zelená
    "Biorhythm", "Crop Rotation", "Gaea's Cradle", "Natural Order", "Seedborn Muse", "Survival of the Fittest",
    "Worldly Tutor",
    // Vícebarevné
    "Aura Shards", "Coalition Victory", "Grand Arbiter Augustin IV", "Notion Thief",
    // Bezbarvé
    "Ancient Tomb", "Chrome Mox", "Field of the Dead", "Glacial Chasm", "Grim Monolith", "Lion's Eye Diamond",
    "Mana Vault", "Mishra's Workshop", "Mox Diamond", "Panoptic Mirror", "The One Ring",
    "The Tabernacle at Pendrell Vale",
]

/// Kdy se seznam Game Changerů naposledy měnil (ukazuje se u hodnocení).
public let gameChangersUpdated = "9. 2. 2026"

/// Oficiální popis bracketů (aktualizace 21. 10. 2025) a poslední změna Game Changerů (9. 2. 2026).
public let bracketRulesSource = URL(string: "https://magic.wizards.com/en/news/announcements/commander-brackets-beta-update-october-21-2025")!
public let gameChangersSource = URL(string: "https://magic.wizards.com/en/news/announcements/commander-brackets-beta-update-february-9-2026")!

/// Ničení zemí ve velkém (mass land denial), které text karty neprozradí obecnou větou.
let massLandDenialNames: Set<String> = [
    "Armageddon", "Ravages of War", "Catastrophe", "Jokulhaups", "Obliterate", "Decree of Annihilation",
    "Ruination", "Winter Orb", "Static Orb", "Rising Waters", "Hokori, Dust Drinker", "Back to Basics",
    "Blood Moon", "Magus of the Moon", "Epicenter", "Wildfire", "Destructive Force", "Burning of Xinye",
    "Global Ruin", "Impending Disaster", "Death Cloud", "Thoughts of Ruin", "Keldon Firebombers", "Sunder",
    "Boom // Bust", "Tectonic Break", "Devastation", "Apocalypse", "Mana Vortex",
    "Contamination", "Infernal Darkness", "Stasis", "Cataclysm", "Worldfire", "Numot, the Devastator",
    "Myojin of Infinite Rage", "Smallpox", "Pox", "Sway of the Stars", "Acid Rain", "Flashfires",
    "Tsunami", "Boil", "Choke", "Price of Glory",
]

/// Známé kombinace dvou karet, které vyhrají nebo udělají nekonečno. Stačí mít obě karty v balíčku
/// (včetně velitele). Druhé číslo je, kolik many stojí obě dohromady (podle toho, jestli jde o „brzkou“ kombinaci).
public struct TwoCardCombo: Hashable, Sendable {
    public var cards: [String]
    /// Co kombinace udělá, česky.
    public var result: String
}

let twoCardCombos: [TwoCardCombo] = {
    func combo(_ first: String, _ second: [String], _ result: String) -> [TwoCardCombo] {
        second.map { TwoCardCombo(cards: [first, $0], result: result) }
    }
    let win = "výhra hned"
    let damage = "nekonečné zranění"
    let mana = "nekonečná mana"
    let life = "nekonečná ztráta životů soupeřů"
    let tokens = "nekonečně bytostí s haste"
    return combo("Thassa's Oracle", ["Demonic Consultation", "Tainted Pact"], win)
        + combo("Laboratory Maniac", ["Demonic Consultation", "Tainted Pact"], win)
        + combo("Jace, Wielder of Mysteries", ["Demonic Consultation", "Tainted Pact"], win)
        + combo("Isochron Scepter", ["Dramatic Reversal"], mana)
        + combo("Kiki-Jiki, Mirror Breaker", [
            "Zealous Conscripts", "Pestermite", "Deceiver Exarch", "Restoration Angel", "Felidar Guardian",
            "Village Bell-Ringer", "Combat Celebrant", "Bounding Krasis", "Corridor Monitor",
        ], tokens)
        + combo("Splinter Twin", ["Pestermite", "Deceiver Exarch", "Zealous Conscripts"], tokens)
        + combo("Saheeli Rai", ["Felidar Guardian", "Splinter Twin"], tokens)
        + combo("Exquisite Blood", ["Sanguine Bond", "Vito, Thorn of the Dusk Rose", "Marauding Blight-Priest"], life)
        + combo("Heliod, Sun-Crowned", ["Walking Ballista"], damage)
        + combo("Mikaeus, the Unhallowed", ["Triskelion", "Walking Ballista"], damage)
        + combo("Devoted Druid", ["Vizier of Remedies"], mana)
        + combo("Dualcaster Mage", ["Twinflame", "Heat Shimmer"], tokens)
        + combo("Basalt Monolith", ["Rings of Brighthearth", "Power Artifact", "Kinnan, Bonder Prodigy"], mana)
        + combo("Grim Monolith", ["Power Artifact"], mana)
        + combo("Food Chain", ["Eternal Scourge", "Misthollow Griffin", "Squee, the Immortal"], mana)
        + combo("Niv-Mizzet, Parun", ["Curiosity", "Ophidian Eye", "Tandem Lookout"], damage)
        + combo("Niv-Mizzet, the Firemind", ["Curiosity", "Ophidian Eye", "Tandem Lookout"], damage)
        + combo("Deadeye Navigator", ["Peregrine Drake", "Palinchron", "Great Whale"], mana)
        + combo("Worldgorger Dragon", ["Animate Dead", "Necromancy", "Dance of the Dead"], mana)
        + combo("Painter's Servant", ["Grindstone"], "celý balíček soupeře do hřbitova")
        + combo("Thopter Foundry", ["Sword of the Meek"], "nekonečně životů a thopterů")
        + combo("Earthcraft", ["Squirrel Nest"], "nekonečně veverek")
        + combo("Pili-Pala", ["Grand Architect"], mana)
        + combo("Chatterfang, Squirrel General", ["Pitiless Plunderer"], life)
        + combo("Mindcrank", ["Duskmantle Guildmage", "Bloodchief Ascension"], "celý balíček soupeře do hřbitova")
        + combo("Sanguine Bond", ["Bloodthirsty Conqueror"], life)
        + combo("Ghostly Flicker", ["Mnemonic Wall", "Archaeomancer"], "nekonečně opakované kouzlo")
}()

/// Anglické jméno karty bez druhé strany („Boom // Bust“ se hledá celé i jako „Boom“).
private func names(_ card: CardPrinting) -> [String] {
    let full = card.name
    let front = full.components(separatedBy: " // ")[0]
    return front == full ? [full] : [full, front]
}

/// Karta je Game Changer.
public func isGameChanger(_ card: CardPrinting) -> Bool {
    names(card).contains(where: gameChangers.contains)
}

/// Ničí, klepe nebo zamyká země všem (mass land denial): jméno ze seznamu nebo věta v textu.
public func isMassLandDenial(_ card: CardPrinting) -> Bool {
    if names(card).contains(where: massLandDenialNames.contains) { return true }
    // „Destroy all other permanents except for lands and tokens“ (Elspeth Tirel, Scourglass) země šetří:
    // část od „except“ do konce věty se nečte.
    let text = (card.oracleText ?? "").lowercased()
        .replacingOccurrences(of: #"except (for )?[^.]*"#, with: "", options: .regularExpression)
    guard !text.isEmpty else { return false }
    let patterns = [
        #"(destroy|exile) all (other )?([a-z, ]+ and )?lands\b"#,
        #"destroy all [a-z, ]*\blands\b"#,
        #"each player sacrifices (all|half the|\w+) lands"#,
        #"return all lands"#,
        #"lands don't untap"#,
        #"nonbasic lands are (mountains|islands|swamps|plains|forests)"#,
        #"players can't untap more than one"#,
    ]
    return patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
}

/// Dává extra tah („take an extra turn“; ne karty, které extra tahy zakazují).
public func givesExtraTurn(_ card: CardPrinting) -> Bool {
    let text = (card.oracleText ?? "").lowercased()
    guard !text.contains("can't take extra turns") else { return false }
    return text.range(of: #"takes? an extra turn"#, options: .regularExpression) != nil
        || text.contains("take two extra turns") || text.contains("takes two extra turns")
}

/// Tutor: hledá v knihovně kartu, která není základní země (do bracketu se od října 2025 nepočítá).
public func isTutor(_ card: CardPrinting) -> Bool {
    let text = (card.oracleText ?? "").lowercased()
    guard text.contains("search your library for") else { return false }
    let landOnly = text.range(
        of: #"search your library for (a|an|up to \w+|two|three) (basic )?(land|forest|island|swamp|mountain|plains)"#,
        options: .regularExpression
    ) != nil
    return !landOnly
}

/// Výsledek hodnocení balíčku podle pravidel bracketů.
public struct BracketAssessment: Hashable, Sendable {
    /// Nejnižší bracket, do kterého balíček podle karet smí (2–4; 1 je o tématu, 5 o metě).
    public var minimum: Int
    public var gameChangers: [String]
    public var massLandDenial: [String]
    public var extraTurns: [String]
    public var combos: [TwoCardCombo]
    /// Kombinace, které jdou zahrát brzy (obě karty dohromady nejvýš za 5 many).
    public var earlyCombos: [TwoCardCombo]
    public var tutors: [String]
    /// Proč nemůže níž: jedna věta za každé pravidlo, které balíček zvedá.
    public var reasons: [String]
}

/// Jméno bracketu: číslo, anglický název a český.
public func bracketName(_ bracket: Int) -> (english: String, czech: String) {
    switch bracket {
    case 1: ("Exhibition", "Ukázkový")
    case 2: ("Core", "Základní")
    case 3: ("Upgraded", "Vylepšený")
    case 4: ("Optimized", "Optimalizovaný")
    default: ("cEDH", "Soutěžní")
    }
}

/// Co bracket znamená, jednou větou (podle popisu Wizards).
public func bracketDescription(_ bracket: Int) -> String {
    switch bracket {
    case 1: "Téma má přednost před silou, výhra je tematická nebo slabá. Počítej aspoň s 9 tahy, než někdo vyhraje."
    case 2:
        "Přímočaré, neoptimalizované balíčky, některé karty jen pro zábavu. Vyhrávají postupně a jde jim v tom zabránit. "
            + "Počítej aspoň s 8 tahy."
    case 3:
        "Silné synergie a kvalitní karty, nejvýš 3 Game Changery. Hru umí ukončit jedním velkým tahem z ruky. "
            + "Počítej aspoň s 6 tahy."
    case 4:
        "Smrtící, spolehlivé a rychlé balíčky bez omezení kromě zakázaných karet, ale ne stavěné na cEDH metu. "
            + "Počítej aspoň se 4 tahy."
    default: "Pečlivě stavěné na soutěžní cEDH metu. Hra může skončit v kterémkoli tahu."
    }
}

/// Hodnocení podle pravidel bracketů: Game Changery, ničení zemí, extra tahy, kombinace dvou karet.
public func assessBracket(_ deck: Deck) -> BracketAssessment {
    let entries = deck.commander + deck.main
    var seen = Set<String>()
    var cards: [CardPrinting] = []
    for entry in entries where seen.insert(entry.card.name).inserted { cards.append(entry.card) }
    var byName: [String: CardPrinting] = [:]
    for card in cards {
        for name in names(card) where byName[name] == nil { byName[name] = card }
    }

    let changers = cards.filter(isGameChanger).map(\.name)
    let landDenial = cards.filter(isMassLandDenial).map(\.name)
    let extra = cards.filter(givesExtraTurn).map(\.name)
    let tutors = cards.filter { isTutor($0) && !isGameChanger($0) }.map(\.name)
    let combos = twoCardCombos.filter { combo in combo.cards.allSatisfy { byName[$0] != nil } }
    let early = combos.filter { combo in
        combo.cards.compactMap { byName[$0] }.reduce(0) { $0 + ManaCost($1.manaCost.components(separatedBy: " // ")[0]).total } <= 5
    }

    var minimum = 2
    var reasons: [String] = []
    if !changers.isEmpty {
        let level = changers.count > 3 ? 4 : 3
        minimum = max(minimum, level)
        reasons.append(
            changers.count > 3
                ? "\(changers.count) Game Changerů (Bracket 3 dovoluje nejvýš 3)"
                : "Game Changery (\(changers.count)) jsou až od Bracketu 3"
        )
    }
    // Tutory pravidla od 21. 10. 2025 neomezují (nejsilnější jsou mezi Game Changery): jen se ukazují.
    if !landDenial.isEmpty {
        minimum = max(minimum, 4)
        reasons.append("Ničení zemí ve velkém je až od Bracketu 4")
    }
    if !early.isEmpty {
        minimum = max(minimum, 4)
        reasons.append("Levná kombinace dvou karet (\(early[0].cards.joined(separator: " + "))) je až od Bracketu 4")
    } else if !combos.isEmpty {
        minimum = max(minimum, 3)
        reasons.append("Kombinace dvou karet je až od Bracketu 3 (a ne brzy ve hře)")
    }
    // Pravidla říkají jen „málo a ne opakovaně za sebou“: 3–4 karty bere appka jako Bracket 3, 5 a víc jako 4.
    if extra.count >= 5 {
        minimum = max(minimum, 4)
        reasons.append("\(extra.count) karet s extra tahem (v Bracketu 2 a 3 jen málo)")
    } else if extra.count >= 3, minimum < 3 {
        minimum = 3
        reasons.append("\(extra.count) karty s extra tahem (v Bracketu 2 jen málo)")
    }
    return BracketAssessment(
        minimum: minimum, gameChangers: changers, massLandDenial: landDenial, extraTurns: extra,
        combos: combos, earlyCombos: early, tutors: tutors, reasons: reasons
    )
}
