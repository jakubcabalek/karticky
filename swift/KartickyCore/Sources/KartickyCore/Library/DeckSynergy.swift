import Foundation

// „Hodí se k balíčku“: návrhy podle karet, které už v balíčku jsou (ne jen podle velitele).
//
// Zdroj jsou stránky karet na EDHREC (`https://json.edhrec.com/pages/cards/<slug>.json`): u každé karty
// seznam karet, které se s ní hrají, s podílem balíčků (`num_decks / potential_decks`) a „lift“
// (kolikrát častěji se hrají spolu, než by odpovídalo náhodě). Pro balíček se sečte přes jeho karty:
// karta, na kterou ukazuje víc karet z balíčku, vyskočí nahoru, a důvod je „protože máš X, Y“.
// Když EDHREC nemá dost (balíčky mimo Commander s málo kartami), záložní dotaz na Scryfall podle
// kmene tvorů nebo schopnosti, kterou má balíček nejčastěji.
//
// Stahování a cache dělá aplikace (`EdhrecClient`, `DeckSuggestionsModel`); tady jen čtení a počty.

/// Karta, která se na EDHREC hraje s danou kartou.
public struct EdhrecCoCard: Hashable, Sendable {
    /// Scryfall id (EDHREC posílá id printingu ze Scryfallu).
    public var id: String
    public var name: String
    /// Kolikrát častěji se karty hrají spolu, než by odpovídalo náhodě (1 = stejně často).
    public var lift: Double?
    public var decks: Int?
    public var potentialDecks: Int?

    public init(id: String, name: String, lift: Double? = nil, decks: Int? = nil, potentialDecks: Int? = nil) {
        self.id = id
        self.name = name
        self.lift = lift
        self.decks = decks
        self.potentialDecks = potentialDecks
    }

    /// Podíl balíčků s kartou, které hrají i tuhle (0…1).
    public var inclusion: Double? {
        guard let decks, let potentialDecks, potentialDecks > 0 else { return nil }
        return Double(decks) / Double(potentialDecks)
    }
}

/// Stránka karty z EDHREC: s čím se hraje (bez seznamů velitelů).
public struct EdhrecCardPage: Hashable, Sendable {
    public var card: String
    public var cards: [EdhrecCoCard]

    public init(card: String, cards: [EdhrecCoCard]) {
        self.card = card
        self.cards = cards
    }
}

extension Edhrec {
    public static let cardBase = "https://json.edhrec.com/pages/cards/"

    public static func cardURL(slug: String) -> URL? {
        URL(string: cardBase + slug + ".json")
    }

    /// Odpověď EDHREC se stránkou karty → seznam karet, které se s ní hrají. Seznamy velitelů
    /// (`newcommanders`, `topcommanders`) se přeskočí, karta ve víc seznamech se počítá jednou.
    /// nil = nečekaný tvar nebo nic použitelného.
    public static func parseCardPage(_ value: JSONValue) -> EdhrecCardPage? {
        guard let dict = value["container"]?["json_dict"], let lists = dict["cardlists"]?.arrayValue else { return nil }
        let name = dict["card"]?["name"]?.stringValue ?? ""
        var seen = Set<String>()
        var cards: [EdhrecCoCard] = []
        for list in lists {
            let tag = list["tag"]?.stringValue ?? ""
            if tag.hasSuffix("commanders") { continue }
            for view in list["cardviews"]?.arrayValue ?? [] {
                guard let id = view["id"]?.stringValue, let cardName = view["name"]?.stringValue, !id.isEmpty, !cardName.isEmpty,
                      seen.insert(synergyKey(cardName)).inserted else { continue }
                cards.append(EdhrecCoCard(
                    id: id, name: cardName, lift: view["lift"]?.numberValue,
                    decks: view["num_decks"]?.numberValue.map { Int($0) },
                    potentialDecks: view["potential_decks"]?.numberValue.map { Int($0) }
                ))
            }
        }
        guard !cards.isEmpty else { return nil }
        return EdhrecCardPage(card: name, cards: cards)
    }
}

/// Klíč pro porovnání karet: anglické jméno přední strany, malými písmeny.
public func synergyKey(_ name: String) -> String {
    (name.components(separatedBy: " // ").first ?? name).trimmingCharacters(in: .whitespaces).lowercased()
}

/// Návrh karty do balíčku.
public struct SynergySuggestion: Hashable, Sendable, Identifiable {
    /// Scryfall id (u záložních návrhů id printingu ze Scryfallu).
    public var id: String
    public var name: String
    public var score: Double
    /// Karty z balíčku, které na návrh ukazují, od nejsilnější („protože máš X, Y“).
    public var reasons: [String]

    public init(id: String, name: String, score: Double, reasons: [String]) {
        self.id = id
        self.name = name
        self.score = score
        self.reasons = reasons
    }
}

/// Návrh s kartou ze Scryfallu (typ, barvy, legalita už jsou známé).
public struct SynergyPick: Hashable, Sendable, Identifiable {
    public var suggestion: SynergySuggestion
    public var card: CardPrinting
    public var owned: Bool
    public var id: String { suggestion.id }

    public init(suggestion: SynergySuggestion, card: CardPrinting, owned: Bool) {
        self.suggestion = suggestion
        self.card = card
        self.owned = owned
    }
}

/// Skupina návrhů podle typu („Tvorové“, „Instanty“ …).
public struct SynergyGroup: Hashable, Sendable, Identifiable {
    public var title: String
    public var picks: [SynergyPick]
    public var id: String { title }
}

/// Záložní téma pro Scryfall: kmen tvorů (`t:elf`) nebo schopnost (`keyword:flying`).
public enum SynergyTheme: Hashable, Sendable {
    case tribe(String)
    case keyword(String)

    /// Část dotazu pro Scryfall.
    public var query: String {
        switch self {
        case .tribe(let type): "t:\(type.lowercased())"
        case .keyword(let keyword): "keyword:\"\(keyword.lowercased())\""
        }
    }

    func matches(_ card: CardPrinting) -> Bool {
        switch self {
        case .tribe(let type): Synergy.creatureTypes(card).contains(type)
        case .keyword(let keyword): card.keywords.contains { $0.caseInsensitiveCompare(keyword) == .orderedSame }
        }
    }
}

/// Záložní dotaz na Scryfall a z čeho vznikl.
public struct SynergyFallback: Hashable, Sendable {
    public var themes: [SynergyTheme]
    /// Celý dotaz včetně formátu a barev.
    public var query: String
    /// Karty balíčku k jednotlivým tématům (pro „protože máš“).
    public var sources: [SynergyTheme: [String]]
}

public enum Synergy {
    /// Kolik karet z balíčku se nejvýš ptá EDHREC (každá stránka je jeden dotaz s odstupem 1 s).
    public static let maxSources = 20
    /// Kolik návrhů nejvýš dohledat na Scryfallu a ukázat.
    public static let maxSuggestions = 60
    /// Lift nad tuhle hodnotu už nepřidává (karty z úzkých balíčků mají lift i 50).
    static let liftCap = 4.0

    /// Karty balíčku, podle kterých hledat: velitel, pak hlavní balíček od naposledy přidané,
    /// bez zemí a každá jednou; nejvýš `limit`.
    public static func sources(_ deck: Deck, limit: Int = maxSources) -> [String] {
        let main = deck.main.enumerated().sorted { lhs, rhs in
            let left = lhs.element.addedAt ?? "", right = rhs.element.addedAt ?? ""
            return left != right ? left > right : lhs.offset < rhs.offset
        }.map(\.element)
        var seen = Set<String>()
        var result: [String] = []
        for entry in deck.commander + main where !isLand(entry.card) {
            guard result.count < limit else { break }
            let name = entry.card.name
            if seen.insert(synergyKey(name)).inserted { result.append(name) }
        }
        return result
    }

    /// Váha jedné karty ze stránky: podíl balíčků × lift (nejvýš 4). Karty, které se s ní hrají méně
    /// než průměrně (lift pod 1, třeba Command Tower), nepřidají nic.
    public static func weight(_ card: EdhrecCoCard) -> Double {
        guard let inclusion = card.inclusion else { return 0 }
        guard let lift = card.lift else { return inclusion }
        guard lift >= 1 else { return 0 }
        return inclusion * min(lift, liftCap)
    }

    /// Součet přes stránky karet balíčku (`source` = jméno karty v balíčku). Karty, které v balíčku už jsou,
    /// se vynechají. Když na kartu ukazuje víc karet z balíčku, dostane navíc 15 % za každou další.
    public static func suggestions(pages: [(source: String, page: EdhrecCardPage)], deck: Deck) -> [SynergySuggestion] {
        let inDeck = Set(deckEntries(deck).map { synergyKey($0.card.name) })
        var byKey: [String: (id: String, name: String, parts: [(source: String, weight: Double)])] = [:]
        for (source, page) in pages {
            for card in page.cards {
                let key = synergyKey(card.name)
                guard !inDeck.contains(key) else { continue }
                let weight = weight(card)
                guard weight > 0 else { continue }
                byKey[key, default: (card.id, card.name, [])].parts.append((source, weight))
            }
        }
        return byKey.values.map { value in
            let parts = value.parts.sorted { $0.weight > $1.weight }
            let sum = parts.reduce(0) { $0 + $1.weight }
            let boost = 1 + 0.15 * Double(parts.count - 1)
            return SynergySuggestion(id: value.id, name: value.name, score: sum * boost, reasons: parts.map(\.source))
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.name < $1.name }
    }

    /// Barvy, do kterých se návrhy musí vejít: barvy velitele; bez velitele barvy karet v balíčku
    /// (nil = žádné omezení, balíček ještě nemá barevnou kartu).
    public static func identity(_ deck: Deck) -> Set<String>? {
        if !deck.commander.isEmpty { return Set(deck.commander.flatMap(\.card.colorIdentity)) }
        let colors = Set((deck.main + deck.sideboard).flatMap(\.card.colorIdentity))
        return colors.isEmpty ? nil : colors
    }

    /// Smí karta do balíčku? V barvách (viz `identity`) a legální ve formátu (karta bez údajů o legalitě projde).
    public static func fits(_ card: CardPrinting, deck: Deck, identity: Set<String>?) -> Bool {
        if let identity, !Set(card.colorIdentity).isSubset(of: identity) { return false }
        if deck.deckFormat != .casual, !card.legalities.isEmpty {
            let status = card.legalities[deck.deckFormat.rawValue]
            if status != "legal" && status != "restricted" { return false }
        }
        return true
    }

    /// Návrhy s kartami ze Scryfallu (`cards` podle `synergyKey` jména): bez karet, které nejsou známé,
    /// nejsou v barvách nebo ve formátu, a bez karet v balíčku. Nejvýš `limit`, podle skóre.
    public static func picks(
        _ suggestions: [SynergySuggestion], cards: [String: CardPrinting], deck: Deck, collection: [CardEntry],
        limit: Int = maxSuggestions
    ) -> [SynergyPick] {
        let identity = identity(deck)
        let inDeck = Set(deckEntries(deck).map { synergyKey($0.card.name) })
        let owned = Set(collection.map { synergyKey($0.card.name) })
        var result: [SynergyPick] = []
        for suggestion in suggestions {
            let key = synergyKey(suggestion.name)
            guard result.count < limit, !inDeck.contains(key), let card = cards[key], fits(card, deck: deck, identity: identity) else { continue }
            result.append(SynergyPick(suggestion: suggestion, card: card, owned: owned.contains(key)))
        }
        return result
    }

    /// Skupiny podle typu (pořadí jako ve statistice balíčku, ostatní na konci); v každé nejdřív
    /// karty ze sbírky, pak podle skóre.
    public static func groups(_ picks: [SynergyPick]) -> [SynergyGroup] {
        var byType: [String: [SynergyPick]] = [:]
        for pick in picks {
            byType[deckShareType(pick.card.typeLine) ?? "", default: []].append(pick)
        }
        return (deckCardTypes + [""]).compactMap { type in
            guard let picks = byType[type] else { return nil }
            let sorted = picks.enumerated().sorted { lhs, rhs in
                lhs.element.owned != rhs.element.owned ? lhs.element.owned : lhs.offset < rhs.offset
            }.map(\.element)
            return SynergyGroup(title: deckTypeNames[type] ?? "Ostatní", picks: sorted)
        }
    }

    // MARK: Záloha přes Scryfall

    /// Podtypy tvora z přední strany („Creature — Elf Druid“ → Elf, Druid).
    static func creatureTypes(_ card: CardPrinting) -> [String] {
        let front = card.typeLine.components(separatedBy: " // ").first ?? card.typeLine
        let parts = front.components(separatedBy: " — ")
        guard parts.count > 1, parts[0].contains("Creature") || parts[0].contains("Kindred") || parts[0].contains("Tribal") else { return [] }
        return parts[1].split(separator: " ").map(String.init)
    }

    /// Záložní dotaz: nejčastější kmen tvorů a nejčastější schopnost, každé aspoň u 3 různých karet balíčku
    /// (bez zemí), s formátem a barvami. nil = balíček nemá žádné téma.
    public static func fallback(_ deck: Deck) -> SynergyFallback? {
        var seen = Set<String>()
        let cards = (deck.commander + deck.main).map(\.card).filter { !isLand($0) && seen.insert(synergyKey($0.name)).inserted }
        func top(_ values: (CardPrinting) -> [String]) -> String? {
            var counts: [String: Int] = [:]
            for card in cards { for value in Set(values(card)) { counts[value, default: 0] += 1 } }
            return counts.filter { $0.value >= 3 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.first?.key
        }
        var themes: [SynergyTheme] = []
        if let tribe = top(creatureTypes) { themes.append(.tribe(tribe)) }
        if let keyword = top(\.keywords) { themes.append(.keyword(keyword)) }
        guard !themes.isEmpty else { return nil }
        var sources: [SynergyTheme: [String]] = [:]
        for theme in themes { sources[theme] = cards.filter(theme.matches).map(\.name) }
        var query = themes.count == 1 ? themes[0].query : "(" + themes.map(\.query).joined(separator: " or ") + ")"
        query += " -t:basic"
        if deck.deckFormat != .casual { query += " legal:\(deck.deckFormat.rawValue)" }
        if let identity = identity(deck) {
            query += " id<=\(identity.isEmpty ? "c" : identity.sorted().joined().lowercased())"
        }
        return SynergyFallback(themes: themes, query: query, sources: sources)
    }

    /// Výsledky záložního dotazu (v pořadí Scryfallu) → návrhy: skóre klesá s pořadím (pod nejslabší
    /// návrhy z EDHREC nespadne pod nulu), důvod jsou až dvě karty balíčku se stejným tématem.
    public static func fallbackSuggestions(_ results: [CardPrinting], fallback: SynergyFallback, deck: Deck) -> [SynergySuggestion] {
        let inDeck = Set(deckEntries(deck).map { synergyKey($0.card.name) })
        var seen = Set<String>()
        return results.enumerated().compactMap { index, card in
            let key = synergyKey(card.name)
            guard !inDeck.contains(key), seen.insert(key).inserted else { return nil }
            let reasons = fallback.themes.filter { $0.matches(card) }.flatMap { fallback.sources[$0] ?? [] }
            var unique = Set<String>()
            return SynergySuggestion(
                id: card.id, name: card.name, score: 0.5 / Double(index + 1),
                reasons: Array(reasons.filter { unique.insert($0).inserted }.prefix(2))
            )
        }
    }

    static func isLand(_ card: CardPrinting) -> Bool {
        (card.typeLine.components(separatedBy: " // ").first ?? card.typeLine).contains("Land")
    }
}
