import Foundation

// „Co poskládám ze sbírky“: balíčky, které jdou postavit z karet, co už mám.
//
// Commander: kandidáti na velitele jsou legendární tvorové (a karty „can be your commander“) ze sbírky.
// Napřed se levně seřadí podle toho, kolik karet ze sbírky se vejde do jejich barev; pro nejlepší pak
// aplikace stáhne stránku velitele z EDHREC a `commanderPlan` spočítá, kolik z doporučených 99 karet mám.
// Bez EDHREC: `collectionThemes` najde v sbírce kmeny tvorů a artefakty na 60karetní balíček.
// Sbírka se nikdy nemění; z plánu vzniká jen online návrh balíčku.

private func buildKey(_ name: String) -> String {
    (name.components(separatedBy: " // ").first ?? name).trimmingCharacters(in: .whitespaces).lowercased()
}

private func frontType(_ card: CardPrinting) -> String {
    card.typeLine.components(separatedBy: " // ").first ?? card.typeLine
}

/// Kandidát na velitele ze sbírky.
public struct CommanderCandidate: Hashable, Sendable, Identifiable {
    public var card: CardPrinting
    /// Kolik různých karet ze sbírky (bez zemí) se vejde do jeho barev.
    public var fitting: Int
    public var id: String { card.id }

    public init(card: CardPrinting, fitting: Int) {
        self.card = card
        self.fitting = fitting
    }
}

/// Plán balíčku k veliteli podle EDHREC: co z doporučených karet mám a co chybí.
public struct CommanderPlan: Hashable, Sendable {
    public var commander: String
    /// Kolik karet má balíček mít bez velitele.
    public var size: Int
    /// Doporučené karty, které mám (podle podílu balíčků na EDHREC).
    public var owned: [EdhrecCard]
    /// Nejhranější doporučené karty, které nemám, do počtu `size`.
    public var missing: [EdhrecCard]

    public var ownedCount: Int { owned.count }

    public init(commander: String, size: Int, owned: [EdhrecCard], missing: [EdhrecCard]) {
        self.commander = commander
        self.size = size
        self.owned = owned
        self.missing = missing
    }
}

/// Téma pro 60karetní balíček z toho, co mám (kmen tvorů nebo artefakty).
public struct CollectionTheme: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case tribe(String)
        case artifacts
    }

    public var kind: Kind
    /// Barvy balíčku (W, U, B, R, G); prázdné = bezbarvý.
    public var colors: [String]
    /// Karty tématu ze sbírky (bez zemí), každá jednou.
    public var cards: [CardPrinting]

    public var id: String { "\(kind)-\(colors.joined())" }

    /// Česky („Elfové“, „Artefakty“); neznámý kmen anglicky.
    public var title: String {
        switch kind {
        case .tribe(let type): CollectionBuild.tribeNames[type] ?? type
        case .artifacts: "Artefakty"
        }
    }
}

public enum CollectionBuild {
    /// Kolik kandidátů na velitele se nejvýš ptá EDHREC (každý je jeden dotaz s odstupem 1 s).
    public static let maxCandidates = 10
    /// Karet bez velitele v Commanderu.
    public static let commanderSize = 99
    /// Kolik nezemí do 60karetního balíčku z tématu (zbytek jsou země).
    public static let themeSpells = 36
    public static let themeLands = 24

    /// Může karta být velitelem? Legendární tvor (přední strana), nebo „can be your commander“;
    /// když má karta údaje o legalitě, musí být legální v Commanderu.
    public static func isCommander(_ card: CardPrinting) -> Bool {
        let front = frontType(card)
        let shape = (front.contains("Legendary") && front.contains("Creature"))
            || (card.oracleText ?? "").localizedCaseInsensitiveContains("can be your commander")
        guard shape else { return false }
        let legal = card.legalities
        return legal.isEmpty || legal["commander"] == "legal"
    }

    /// Kandidáti na velitele ze sbírky: každý jednou, seřazení podle toho, kolik různých karet ze sbírky
    /// (bez zemí, kromě něj) se vejde do jeho barev; nejvýš `limit`.
    public static func candidates(_ collection: [CardEntry], limit: Int = maxCandidates) -> [CommanderCandidate] {
        var seen = Set<String>()
        let unique = collection.map(\.card).filter { seen.insert(buildKey($0.name)).inserted }
        let spells = unique.filter { !frontType($0).contains("Land") }
        var result: [CommanderCandidate] = []
        for card in unique where isCommander(card) {
            let identity = Set(card.colorIdentity)
            let fitting = spells.filter { $0.name != card.name && Set($0.colorIdentity).isSubset(of: identity) }.count
            result.append(CommanderCandidate(card: card, fitting: fitting))
        }
        return Array(result.sorted { $0.fitting != $1.fitting ? $0.fitting > $1.fitting : $0.card.name < $1.card.name }.prefix(limit))
    }

    /// Plán k veliteli ze stránky EDHREC: doporučené karty (každá jednou, bez velitele) podle podílu balíčků;
    /// do balíčku nejdřív ty, které mám, zbytek do `size` doplní nejhranější, které nemám.
    public static func commanderPlan(_ page: EdhrecPage, commander: String, collection: [CardEntry], size: Int = commanderSize) -> CommanderPlan {
        let owned = Set(collection.map { buildKey($0.card.name) })
        var seen: Set<String> = [buildKey(commander)]
        let cards = page.sections.flatMap(\.cards)
            .filter { seen.insert(buildKey($0.name)).inserted }
            .enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.inclusion ?? 0, right = rhs.element.inclusion ?? 0
                return left != right ? left > right : lhs.offset < rhs.offset
            }
            .map(\.element)
        let mine = Array(cards.filter { owned.contains(buildKey($0.name)) }.prefix(size))
        let missing = Array(cards.filter { !owned.contains(buildKey($0.name)) }.prefix(size - mine.count))
        return CommanderPlan(commander: commander, size: size, owned: mine, missing: missing)
    }

    /// Kmen tvorů z přední strany („Creature — Elf Druid“ → Elf, Druid).
    static func creatureTypes(_ card: CardPrinting) -> [String] {
        let parts = frontType(card).components(separatedBy: " — ")
        guard parts.count > 1, parts[0].contains("Creature") || parts[0].contains("Kindred") else { return [] }
        return parts[1].split(separator: " ").map(String.init)
    }

    /// Barvy tématu: barvy, které má aspoň čtvrtina karet, nejvýš 3 nejčastější (v pořadí WUBRG).
    static func themeColors(_ cards: [CardPrinting]) -> [String] {
        var counts: [String: Int] = [:]
        for card in cards { for color in Set(card.colorIdentity) { counts[color, default: 0] += 1 } }
        let chosen = counts.filter { $0.value * 4 >= cards.count }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(3).map(\.key)
        return ["W", "U", "B", "R", "G"].filter(chosen.contains)
    }

    /// Témata ze sbírky: kmeny tvorů (počítají se i karty, které kmen zmiňují v textu, např. „Elf“ u lorda)
    /// a artefakty. Karty mimo barvy tématu se vynechají; téma musí mít aspoň `minimum` karet.
    /// Seřazená podle počtu karet, nejvýš `limit`.
    public static func themes(_ collection: [CardEntry], minimum: Int = 8, limit: Int = 6) -> [CollectionTheme] {
        var seen = Set<String>()
        let spells = collection.map(\.card).filter { !frontType($0).contains("Land") && seen.insert(buildKey($0.name)).inserted }
        var tribes: [String: [CardPrinting]] = [:]
        for card in spells {
            for type in Set(creatureTypes(card)) { tribes[type, default: []].append(card) }
        }
        var candidates: [(CollectionTheme.Kind, [CardPrinting])] = tribes.map { type, cards in
            let plural = irregularPlurals[type] ?? "\(type)s"
            let pattern = "\\b(\(type)|\(plural))\\b"
            let mentions = spells.filter { card in
                !cards.contains(card) && (card.oracleText ?? "").range(of: pattern, options: .regularExpression) != nil
            }
            return (.tribe(type), cards + mentions)
        }
        candidates.append((.artifacts, spells.filter { frontType($0).contains("Artifact") }))
        let themes: [CollectionTheme] = candidates.compactMap { kind, cards in
            guard cards.count >= minimum else { return nil }
            let colors = themeColors(cards)
            let fitting = cards.filter { Set($0.colorIdentity).isSubset(of: Set(colors)) }
            guard fitting.count >= minimum else { return nil }
            return CollectionTheme(kind: kind, colors: colors, cards: fitting.sorted { ($0.cmc ?? 0, $0.name) < ($1.cmc ?? 0, $1.name) })
        }
        return Array(themes.sorted { lhs, rhs in
            lhs.cards.count != rhs.cards.count ? lhs.cards.count > rhs.cards.count : lhs.title < rhs.title
        }.prefix(limit))
    }

    /// Základní země ze sbírky pro barvy tématu: `count` kusů rozdělených rovnoměrně mezi barvy
    /// (jen co ve sbírce je). Vrací výtisk a počet kusů.
    public static func basicLands(for colors: [String], in collection: [CardEntry], count: Int = themeLands) -> [(card: CardPrinting, quantity: Int)] {
        let names = ["W": "Plains", "U": "Island", "B": "Swamp", "R": "Mountain", "G": "Forest"]
        let wanted = colors.compactMap { names[$0] }
        guard !wanted.isEmpty else { return [] }
        var result: [(card: CardPrinting, quantity: Int)] = []
        for (index, name) in wanted.enumerated() {
            let share = count / wanted.count + (index < count % wanted.count ? 1 : 0)
            let entries = collection.filter { $0.card.name == name }
            let owned = entries.reduce(0) { $0 + $1.quantity }
            guard let first = entries.first, owned > 0 else { continue }
            result.append((first.card, min(share, owned)))
        }
        return result
    }

    static let irregularPlurals = ["Elf": "Elves", "Dwarf": "Dwarves", "Wolf": "Wolves", "Werewolf": "Werewolves", "Zombie": "Zombies"]

    /// České jména častých kmenů.
    static let tribeNames: [String: String] = [
        "Elf": "Elfové", "Goblin": "Goblini", "Zombie": "Zombie", "Vampire": "Upíři", "Merfolk": "Mořský lid",
        "Dragon": "Draci", "Angel": "Andělé", "Demon": "Démoni", "Human": "Lidé", "Wizard": "Čarodějové",
        "Soldier": "Vojáci", "Knight": "Rytíři", "Spirit": "Duchové", "Sliver": "Slivery", "Dinosaur": "Dinosauři",
        "Cat": "Kočky", "Bird": "Ptáci", "Beast": "Šelmy", "Faerie": "Víly", "Rogue": "Zloději", "Warrior": "Válečníci",
        "Cleric": "Klerici", "Druid": "Druidi", "Shaman": "Šamani", "Pirate": "Piráti", "Dwarf": "Trpaslíci",
        "Elemental": "Elementálové", "Wolf": "Vlci", "Werewolf": "Vlkodlaci", "Skeleton": "Kostlivci", "Horror": "Hrůzy",
        "Eldrazi": "Eldrazi", "Hydra": "Hydry", "Giant": "Obři", "Snake": "Hadi", "Squirrel": "Veverky", "Rat": "Krysy",
        "Insect": "Hmyz", "Phyrexian": "Phyrexiané", "Artificer": "Konstruktéři", "Ninja": "Nindžové", "Samurai": "Samurajové",
    ]
}
