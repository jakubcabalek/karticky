import Foundation

// Doporučení k veliteli z EDHREC (`https://json.edhrec.com/pages/commanders/<slug>.json`).
// Tady je jen adresa, čtení odpovědi a seřazení pro obrazovku; stahování a cache dělá aplikace.

/// Karta doporučená k veliteli.
public struct EdhrecCard: Hashable, Sendable, Identifiable {
    /// Scryfall id (EDHREC posílá id printingu ze Scryfallu).
    public var id: String
    public var name: String
    /// O kolik častěji se karta hraje s tímhle velitelem než jinde (−1…1).
    public var synergy: Double?
    /// Kolik balíčků s tímhle velitelem ji hraje a kolik by mohlo (barvy sedí).
    public var decks: Int?
    public var potentialDecks: Int?

    public init(id: String, name: String, synergy: Double? = nil, decks: Int? = nil, potentialDecks: Int? = nil) {
        self.id = id
        self.name = name
        self.synergy = synergy
        self.decks = decks
        self.potentialDecks = potentialDecks
    }

    /// Podíl balíčků s velitelem, které kartu hrají (0…1).
    public var inclusion: Double? {
        guard let decks, let potentialDecks, potentialDecks > 0 else { return nil }
        return Double(decks) / Double(potentialDecks)
    }

    /// Obrázek z CDN Scryfallu podle id (bez dotazu na API); jen u id ve tvaru UUID.
    public var imageURL: URL? {
        let chars = Array(id.lowercased())
        guard chars.count == 36, UUID(uuidString: id) != nil else { return nil }
        return URL(string: "https://cards.scryfall.io/normal/front/\(chars[0])/\(chars[1])/\(id.lowercased()).jpg")
    }
}

/// Jedna skupina doporučení („Bytosti“, „Nejhranější“…).
public struct EdhrecSection: Hashable, Sendable, Identifiable {
    public var tag: String
    /// Česky podle `tag`, jinak nadpis z EDHREC.
    public var title: String
    public var cards: [EdhrecCard]
    public var id: String { tag }

    public init(tag: String, title: String, cards: [EdhrecCard]) {
        self.tag = tag
        self.title = title
        self.cards = cards
    }
}

/// Stránka velitele z EDHREC.
public struct EdhrecPage: Hashable, Sendable {
    public var commander: String
    /// Kolik balíčků s tímhle velitelem EDHREC zná.
    public var decks: Int?
    public var sections: [EdhrecSection]

    public init(commander: String, decks: Int?, sections: [EdhrecSection]) {
        self.commander = commander
        self.decks = decks
        self.sections = sections
    }
}

public enum Edhrec {
    public static let base = "https://json.edhrec.com/pages/commanders/"

    /// Česká jména skupin. Neznámá skupina zůstane s nadpisem z EDHREC.
    static let titles: [String: String] = [
        "newcards": "Nové karty",
        "highsynergycards": "Nejvyšší synergie",
        "topcards": "Nejhranější",
        "highliftcards": "Typické pro tohohle velitele",
        "gamechangers": "Game changery",
        "creatures": "Bytosti",
        "instants": "Instanty",
        "sorceries": "Sorcery",
        "utilityartifacts": "Artefakty",
        "enchantments": "Enchantmenty",
        "battles": "Bitvy",
        "planeswalkers": "Planeswalkeři",
        "utilitylands": "Užitečné země",
        "manaartifacts": "Artefakty na manu",
        "lands": "Země",
    ]

    /// Jméno karty → část adresy na EDHREC: přední strana, bez diakritiky a apostrofů,
    /// ostatní znaky kromě písmen a číslic jako jedna pomlčka („Atraxa, Praetors' Voice“ → „atraxa-praetors-voice“).
    public static func slug(_ name: String) -> String {
        let front = name.components(separatedBy: " // ").first ?? name
        let folded = front.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
        var result = ""
        var pendingDash = false
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                if pendingDash, !result.isEmpty { result.append("-") }
                pendingDash = false
                result.unicodeScalars.append(scalar)
            } else {
                pendingDash = true
            }
        }
        return result
    }

    /// Adresy, které zkusit, od nejlepší: dvojice velitelů (partneři, jména seřazená jako na EDHREC),
    /// pak každý velitel zvlášť.
    public static func pageSlugs(commanders: [String]) -> [String] {
        let slugs = commanders.map(slug).filter { !$0.isEmpty }
        var result: [String] = []
        if slugs.count > 1 { result.append(slugs.sorted().joined(separator: "-")) }
        for slug in slugs where !result.contains(slug) { result.append(slug) }
        return result
    }

    public static func url(slug: String) -> URL? {
        URL(string: base + slug + ".json")
    }

    /// Odpověď EDHREC → stránka. nil = nečekaný tvar (nic nespadne). Karty bez jména nebo id se přeskočí,
    /// prázdné skupiny vynechají.
    public static func parse(_ value: JSONValue) -> EdhrecPage? {
        guard let dict = value["container"]?["json_dict"], let lists = dict["cardlists"]?.arrayValue else { return nil }
        let card = dict["card"]
        let commander = card?["name"]?.stringValue ?? value["header"]?.stringValue ?? ""
        let sections: [EdhrecSection] = lists.compactMap { list in
            guard let tag = list["tag"]?.stringValue else { return nil }
            let cards = (list["cardviews"]?.arrayValue ?? []).compactMap { view -> EdhrecCard? in
                guard let id = view["id"]?.stringValue, let name = view["name"]?.stringValue, !id.isEmpty, !name.isEmpty else { return nil }
                return EdhrecCard(
                    id: id, name: name, synergy: view["synergy"]?.numberValue,
                    decks: view["num_decks"]?.numberValue.map { Int($0) },
                    potentialDecks: view["potential_decks"]?.numberValue.map { Int($0) }
                )
            }
            guard !cards.isEmpty else { return nil }
            return EdhrecSection(tag: tag, title: titles[tag] ?? list["header"]?.stringValue ?? tag, cards: cards)
        }
        guard !sections.isEmpty else { return nil }
        return EdhrecPage(commander: commander, decks: card?["num_decks"]?.numberValue.map { Int($0) }, sections: sections)
    }
}

/// Doporučení pro konkrétní balíček: bez karet, které už v balíčku jsou, a v každé skupině nejdřív ty,
/// které mám ve sbírce (jinak pořadí z EDHREC). Porovnává se anglické jméno přední strany.
public func edhrecRecommendations(_ page: EdhrecPage, deck: Deck, collection: [CardEntry]) -> [EdhrecSection] {
    func key(_ name: String) -> String { (name.components(separatedBy: " // ").first ?? name).lowercased() }
    let inDeck = Set(deckEntries(deck).map { key($0.card.name) })
    let owned = Set(collection.map { key($0.card.name) })
    return page.sections.compactMap { section in
        let cards = section.cards.filter { !inDeck.contains(key($0.name)) }
        guard !cards.isEmpty else { return nil }
        let sorted = cards.filter { owned.contains(key($0.name)) } + cards.filter { !owned.contains(key($0.name)) }
        return EdhrecSection(tag: section.tag, title: section.title, cards: sorted)
    }
}

/// Mám kartu ve sbírce? (Pro štítek „Máš“ u doporučení.)
public func ownsCard(named name: String, in collection: [CardEntry]) -> Bool {
    let key = (name.components(separatedBy: " // ").first ?? name).lowercased()
    return collection.contains { ($0.card.name.components(separatedBy: " // ").first ?? $0.card.name).lowercased() == key }
}
