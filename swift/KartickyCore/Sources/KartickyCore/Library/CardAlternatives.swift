import Foundation

// „Všechny verze“ a „Levnější alternativy“ v detailu karty.
// Verze: všechny tisky karty ze Scryfallu s tím, čím se liší (showcase, bez okraje, foil …).
// Stejná karta pod jiným jménem (Universes Beyond a jejich „Universes Within“ dvojčata, Godzilla
// jména, …): stejný text pravidel, kde vlastní jméno karty nahradí „~“, stejná mana a typ.
// Podobné karty: Scryfall hledá podle typu, barev, many a nejtypičtějších vět textu, pořadí určí
// `Alternatives.similarity` (shoda textu, typu, many a schopností).

/// Jeden tisk karty s tím, čím se liší od běžného (ze syrové odpovědi Scryfallu).
public struct CardVersion: Hashable, Sendable, Identifiable {
    public var printing: CardPrinting
    public var released: String
    public var setType: String
    /// Česky: „showcase“, „bez okraje“, „rozšířená ilustrace“, „číslovaná“ …
    public var treatments: [String]
    /// „nonfoil“, „foil“, „etched“.
    public var finishes: [String]
    /// Jméno vytištěné na kartě, když se liší od jména v pravidlech (Godzilla, Universes Within …).
    public var flavorName: String?
    public var digital: Bool

    public var id: String { printing.id }

    /// Nejnižší cena tisku v eurech (obyčejná nebo foil).
    public var lowestEur: Double? {
        let prices = printing.prices
        return [prices.eur, prices.eurFoil].compactMap { $0 }.min()
    }

    public var lowestUsd: Double? {
        let prices = printing.prices
        return [prices.usd, prices.usdFoil].compactMap { $0 }.min()
    }

    public init(printing: CardPrinting, released: String = "", setType: String = "", treatments: [String] = [],
                finishes: [String] = [], flavorName: String? = nil, digital: Bool = false) {
        self.printing = printing
        self.released = released
        self.setType = setType
        self.treatments = treatments
        self.finishes = finishes
        self.flavorName = flavorName
        self.digital = digital
    }

    public init(scryfall raw: JSONValue) {
        let strings: (String) -> [String] = { key in (raw[key]?.arrayValue ?? []).compactMap(\.stringValue) }
        let flavor = raw["flavor_name"]?.stringValue
            ?? (raw["card_faces"]?.arrayValue ?? []).compactMap { $0["flavor_name"]?.stringValue }.first
        self.init(
            printing: parseCard(raw),
            released: raw["released_at"]?.stringValue ?? "",
            setType: raw["set_type"]?.stringValue ?? "",
            treatments: Alternatives.treatments(
                border: raw["border_color"]?.stringValue, frame: raw["frame"]?.stringValue,
                frameEffects: strings("frame_effects"), promoTypes: strings("promo_types"),
                fullArt: raw["full_art"] == .bool(true), textless: raw["textless"] == .bool(true),
                promo: raw["promo"] == .bool(true)
            ),
            finishes: strings("finishes"),
            flavorName: flavor.flatMap { $0.isEmpty ? nil : $0 },
            digital: raw["digital"] == .bool(true)
        )
    }
}

/// Podobná karta a jak moc je podobná (0–1).
public struct CardAlternative: Hashable, Sendable, Identifiable {
    public var version: CardVersion
    public var similarity: Double
    /// Stejný text pravidel pod jiným jménem.
    public var sameRules: Bool

    public var id: String { version.id }

    public init(version: CardVersion, similarity: Double, sameRules: Bool) {
        self.version = version
        self.similarity = similarity
        self.sameRules = sameRules
    }
}

public enum Alternatives {
    // MARK: - Verze

    /// Česká jména úprav tisku. Neznámé druhy promo se vynechají.
    public static func treatments(
        border: String?, frame: String?, frameEffects: [String], promoTypes: [String],
        fullArt: Bool, textless: Bool, promo: Bool
    ) -> [String] {
        var result: [String] = []
        func add(_ text: String) { if !result.contains(text) { result.append(text) } }
        let effects: [String: String] = [
            "showcase": "showcase", "extendedart": "rozšířená ilustrace", "etched": "etched",
            "inverted": "obrácený rám", "fullart": "celá ilustrace", "shatteredglass": "rozbité sklo",
        ]
        for effect in frameEffects { if let label = effects[effect] { add(label) } }
        if border == "borderless" { add("bez okraje") }
        if fullArt { add("celá ilustrace") }
        if textless { add("bez textu") }
        if frame == "1993" || frame == "1997", !promoTypes.contains("boosterfun") || frameEffects.isEmpty { add("retro rám") }
        let promos: [String: String] = [
            "serialized": "číslovaná", "textured": "texturovaná", "galaxyfoil": "galaxy foil", "surgefoil": "surge foil",
            "halofoil": "halo foil", "confettifoil": "confetti foil", "fracturefoil": "fracture foil",
            "oilslick": "oil slick", "neonink": "neonová", "stepandcompleat": "step-and-compleat foil",
            "gilded": "gilded foil", "raisedfoil": "raised foil", "doublerainbow": "double rainbow",
            "prerelease": "prerelease", "promopack": "promo balíček", "buyabox": "za krabici", "bundle": "z bundlu",
            "datestamped": "s datem", "stamped": "razítko", "judgegift": "pro rozhodčí", "boxtopper": "box topper",
            "manafoil": "mana foil", "firstplacefoil": "first place foil", "rainbowfoil": "rainbow foil",
            "dossier": "dossier", "invisibleink": "neviditelný inkoust", "ripplefoil": "ripple foil",
        ]
        for type in promoTypes { if let label = promos[type] { add(label) } }
        if promo, result.isEmpty { add("promo") }
        return result
    }

    /// Verze seřazené: nejnovější první, digitální (Arena, MTGO) vynechané.
    public static func paperVersions(_ versions: [CardVersion]) -> [CardVersion] {
        versions.filter { !$0.digital }.sorted {
            if $0.released != $1.released { return $0.released > $1.released }
            return $0.printing.collectorNumber.localizedStandardCompare($1.printing.collectorNumber) == .orderedAscending
        }
    }

    /// Nejlevnější papírová verze (v eurech, jinak v dolarech).
    public static func cheapest(_ versions: [CardVersion]) -> CardVersion? {
        let priced = versions.filter { !$0.digital && $0.lowestEur != nil }
        if let best = priced.min(by: { ($0.lowestEur ?? 0) < ($1.lowestEur ?? 0) }) { return best }
        return versions.filter { !$0.digital && $0.lowestUsd != nil }.min { ($0.lowestUsd ?? 0) < ($1.lowestUsd ?? 0) }
    }

    // MARK: - Text pravidel bez jména

    /// Jména, kterými karta mluví sama o sobě: celé jméno, jména stran a u legend krátké jméno před čárkou
    /// („Rick, Steadfast Leader“ → „Rick“).
    static func selfNames(_ name: String) -> [String] {
        var names: [String] = []
        let faces = name.components(separatedBy: " // ")
        for face in [name] + faces where !face.isEmpty {
            names.append(face)
            if let comma = face.firstIndex(of: ","), face.distance(from: face.startIndex, to: comma) >= 3 {
                names.append(String(face[..<comma]))
            }
            // „Gandalf the Grey“ → „Gandalf“: krátké jméno (jedno slovo) před „ the “.
            if let range = face.range(of: " the "), face.distance(from: face.startIndex, to: range.lowerBound) >= 4 {
                let short = String(face[..<range.lowerBound])
                if !short.contains(" ") { names.append(short) }
            }
        }
        return Array(Set(names)).sorted { $0.count > $1.count }
    }

    /// Text pravidel, kde vlastní jméno karty je „~“ a mezery jsou sjednocené.
    public static func rulesText(_ text: String?, name: String) -> String {
        var result = text ?? ""
        for own in selfNames(name) {
            result = result.replacingOccurrences(of: own, with: "~")
        }
        return result
            .replacingOccurrences(of: "\u{2212}", with: "-")
            .split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
            .joined(separator: " ")
    }

    /// Stejná karta pod jiným jménem: jiné jméno, ale stejný text bez jména, mana, síla a odolnost a typ
    /// (podtypy se smí lišit, např. Equipment zůstane, ale kmen tvora se u Universes Beyond mění).
    public static func sameRules(_ card: CardPrinting, _ other: CardPrinting) -> Bool {
        guard card.name != other.name, card.oracleId == nil || card.oracleId != other.oracleId else { return false }
        let text = rulesText(card.oracleText, name: card.name)
        guard !text.isEmpty else { return false }
        return text == rulesText(other.oracleText, name: other.name)
            && card.manaCost == other.manaCost
            && card.power == other.power && card.toughness == other.toughness
            && mainTypes(card.typeLine) == mainTypes(other.typeLine)
    }

    // MARK: - Dotazy na Scryfall

    /// Hlavní typy bez podtypů a nadtypů kromě Legendary („Legendary Artifact — Equipment“ → [artifact, legendary]).
    static func mainTypes(_ typeLine: String) -> Set<String> {
        let front = typeLine.components(separatedBy: " // ").first ?? typeLine
        let left = front.components(separatedBy: "—").first ?? front
        let words = left.lowercased().split(separator: " ").map(String.init)
        return Set(words.filter { ["artifact", "creature", "enchantment", "instant", "sorcery", "land", "planeswalker",
                                   "battle", "kindred", "tribal", "legendary"].contains($0) })
    }

    static func subtypes(_ typeLine: String) -> Set<String> {
        let front = typeLine.components(separatedBy: " // ").first ?? typeLine
        let parts = front.components(separatedBy: "—")
        guard parts.count > 1 else { return [] }
        return Set(parts[1].lowercased().split(separator: " ").map(String.init))
    }

    /// Kusy textu bez jména karty a bez uvozovek, pro `o:"…"` (nejdelší první, nejvýš `limit`).
    static func textFragments(_ text: String, limit: Int) -> [String] {
        // Věty zvlášť: rulesText spojí řádky mezerou a Scryfall o:"…" přes konec řádku nenajde.
        let pieces = text.replacingOccurrences(of: ". ", with: ".\n")
            .components(separatedBy: CharacterSet(charactersIn: "~\"\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 6 }
        var seen = Set<String>()
        let unique = pieces.filter { seen.insert($0).inserted }
        return Array(unique.sorted { $0.count > $1.count }.prefix(limit))
    }

    /// Dotaz na kartu se stejným textem pod jiným jménem. nil = karta bez textu (vanilla tvory hledat nemá smysl).
    public static func sameRulesQuery(_ card: CardPrinting) -> String? {
        let fragments = textFragments(rulesText(card.oracleText, name: card.name), limit: 5)
        guard !fragments.isEmpty else { return nil }
        var parts = fragments.map { "o:\"\($0)\"" }
        parts += mainTypes(card.typeLine).filter { $0 != "legendary" }.sorted().map { "t:\($0)" }
        if let cmc = card.cmc { parts.append("mv=\(formatNumber(cmc))") }
        if let oracleId = card.oracleId { parts.append("-oracleid:\(oracleId)") } else { parts.append("-!\"\(card.name)\"") }
        parts.append("game:paper")
        return parts.joined(separator: " ")
    }

    /// Dotaz na podobné karty: stejné hlavní typy, barvy v rámci barev karty, mana ±1 a aspoň jedna
    /// z typických vět nebo schopností. `prefer:eur-low` vrátí od každé karty nejlevnější tisk.
    public static func similarQuery(_ card: CardPrinting) -> String? {
        let text = rulesText(card.oracleText, name: card.name)
        let phrases = keyPhrases(text, limit: 4)
        let keywords = card.keywords.prefix(3).map { "keyword:\"\($0.lowercased())\"" }
        let granted = abilities(card).subtracting(card.keywords.map { $0.lowercased() }).sorted().prefix(3)
            .map { "o:\"\($0)\"" }
        let hooks = phrases.map { "o:\"\($0)\"" } + keywords + granted
        guard !hooks.isEmpty else { return nil }
        var parts: [String] = []
        parts += mainTypes(card.typeLine).filter { $0 != "legendary" }.sorted().map { "t:\($0)" }
        let subs = subtypes(card.typeLine).intersection(["equipment", "aura", "vehicle", "saga", "curse", "class", "role"])
        parts += subs.sorted().map { "t:\($0)" }
        let identity = card.colorIdentity.joined().lowercased()
        parts.append("id<=\(identity.isEmpty ? "c" : identity)")
        if let cmc = card.cmc {
            parts.append("mv>=\(formatNumber(max(0, cmc - 1)))")
            parts.append("mv<=\(formatNumber(cmc + 1))")
        }
        parts.append(hooks.count == 1 ? hooks[0] : "(" + hooks.joined(separator: " or ") + ")")
        if let oracleId = card.oracleId { parts.append("-oracleid:\(oracleId)") } else { parts.append("-!\"\(card.name)\"") }
        parts += ["game:paper", "prefer:eur-low"]
        return parts.joined(separator: " ")
    }

    /// Typické věty: jednotlivé věty textu bez čísel a připomínek v závorkách, krátké (do 40 znaků) části
    /// vět s „gets“, „deals“, „draw“ … tak, aby je Scryfall našel i s jinými čísly.
    static func keyPhrases(_ text: String, limit: Int) -> [String] {
        let withoutReminders = text.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
        let sentences = withoutReminders.components(separatedBy: CharacterSet(charactersIn: ".\n:,;\""))
        var phrases: [String] = []
        for sentence in sentences {
            // Úseky mezi čísly, symboly many a „~“, aby se našly i karty s jinými hodnotami.
            let chunks = sentence.components(separatedBy: CharacterSet(charactersIn: "~{}+-/0123456789X"))
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.count >= 8 && $0.split(separator: " ").count >= 2 }
            for chunk in chunks.map(shortened) where !phrases.contains(chunk) && !boring.contains(chunk.lowercased()) {
                phrases.append(chunk)
            }
        }
        return Array(phrases.sorted { informative($0) > informative($1) }.prefix(limit))
    }

    /// Nejvýš 40 znaků, uříznuto na celém slově.
    private static func shortened(_ chunk: String) -> String {
        var result = ""
        for word in chunk.split(separator: " ") {
            let next = result.isEmpty ? String(word) : result + " " + word
            if next.count > 40, !result.isEmpty { break }
            result = next
        }
        return result
    }

    private static let boring: Set<String> = ["at the beginning of", "until end of turn", "you control", "target creature"]

    private static func informative(_ phrase: String) -> Int {
        phrase.split(separator: " ").filter { !stopWords.contains($0.lowercased()) }.count
    }

    // MARK: - Podobnost

    private static let stopWords: Set<String> = [
        "a", "an", "the", "of", "to", "and", "or", "it", "its", "this", "that", "you", "your", "with", "for", "on",
        "in", "is", "as", "at", "by", "be", "if", "may", "gets", "get", "has", "have", "until", "end", "turn",
    ]

    /// Slova textu bez čísel a jména (čísla → „#“), páry sousedních slov pro shodu vět.
    static func shingles(_ text: String) -> Set<String> {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\b(?:[0-9]+|x)\\b", with: "#", options: .regularExpression)
        let words = normalized.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "#~{}+-/")).inverted)
            .filter { !$0.isEmpty }
        var result = Set(words.filter { !stopWords.contains($0) })
        if words.count > 1 {
            for index in 0..<(words.count - 1) { result.insert(words[index] + " " + words[index + 1]) }
        }
        return result
    }

    static func jaccard(_ lhs: Set<String>, _ rhs: Set<String>) -> Double {
        let union = lhs.union(rhs).count
        return union == 0 ? 0 : Double(lhs.intersection(rhs).count) / Double(union)
    }

    /// Schopnosti, které karta má nebo dává (i „Equipped creature has trample“), a mana z ťuknutí.
    static let abilityWords = [
        "flying", "first strike", "double strike", "deathtouch", "lifelink", "trample", "vigilance", "haste", "menace",
        "reach", "hexproof", "indestructible", "ward", "defender", "flash", "protection from", "shroud", "prowess",
        "can't be blocked", "can't be countered", "{t}: add",
    ]

    static func abilities(_ card: CardPrinting) -> Set<String> {
        let text = rulesText(card.oracleText, name: card.name).lowercased()
            .replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
        var result = Set(abilityWords.filter { text.contains($0) })
        result.formUnion(card.keywords.map { $0.lowercased() })
        return result
    }

    /// Podobnost 0–1: text (40 %), schopnosti (25 %), typy a podtypy (15 %), mana (10 %), síla/odolnost (10 %).
    /// Stejný text pod jiným jménem = 1.
    public static func similarity(_ card: CardPrinting, _ other: CardPrinting) -> Double {
        if sameRules(card, other) { return 1 }
        let text = jaccard(shingles(rulesText(card.oracleText, name: card.name)),
                           shingles(rulesText(other.oracleText, name: other.name)))
        let types = 0.6 * jaccard(mainTypes(card.typeLine), mainTypes(other.typeLine))
            + 0.4 * (subtypes(card.typeLine).isEmpty && subtypes(other.typeLine).isEmpty
                ? 1 : jaccard(subtypes(card.typeLine), subtypes(other.typeLine)))
        let mana: Double = {
            guard let lhs = card.cmc, let rhs = other.cmc else { return 0.5 }
            return max(0, 1 - abs(lhs - rhs) / 3)
        }()
        let abilitySets = (abilities(card), abilities(other))
        // Hlavně kolik schopností původní karty alternativa taky má (ne kolik má navíc).
        let ability: Double = abilitySets.0.isEmpty
            ? (abilitySets.1.isEmpty ? 1 : 0.5)
            : 0.7 * Double(abilitySets.0.intersection(abilitySets.1).count) / Double(abilitySets.0.count)
                + 0.3 * jaccard(abilitySets.0, abilitySets.1)
        var body = 1.0
        if let power = card.power, let otherPower = other.power, let toughness = card.toughness, let otherToughness = other.toughness {
            body = (power == otherPower ? 0.5 : 0) + (toughness == otherToughness ? 0.5 : 0)
        } else if (card.power == nil) != (other.power == nil) {
            body = 0
        }
        return min(0.99, 0.4 * text + 0.25 * ability + 0.15 * types + 0.1 * mana + 0.1 * body)
    }

    /// Alternativy seřazené: stejná pravidla první, pak podle podobnosti (po 2,5 %) a v ní od nejlevnější.
    /// Karty pod `minimum` podobnosti se vynechají; `cheaperThan` nechá jen levnější (karty bez ceny ne).
    /// `price` vybírá cenu (výchozí nejnižší v eurech).
    public static func rank(
        _ card: CardPrinting, candidates: [CardVersion], minimum: Double = 0.3, cheaperThan: Double? = nil, limit: Int = 20,
        price: (CardVersion) -> Double? = { $0.lowestEur }
    ) -> [CardAlternative] {
        var seen = Set<String>()
        let scored = candidates.compactMap { version -> CardAlternative? in
            let other = version.printing
            guard !version.digital, other.name != card.name, seen.insert(other.oracleId ?? other.name).inserted else { return nil }
            if let cheaperThan {
                guard let amount = price(version), amount < cheaperThan else { return nil }
            }
            let score = similarity(card, other)
            guard score >= minimum else { return nil }
            return CardAlternative(version: version, similarity: score, sameRules: score >= 1)
        }
        return Array(scored.sorted {
            if $0.sameRules != $1.sameRules { return $0.sameRules }
            let lhs = ($0.similarity * 40).rounded(), rhs = ($1.similarity * 40).rounded()
            if lhs != rhs { return lhs > rhs }
            return (price($0.version) ?? .infinity) < (price($1.version) ?? .infinity)
        }.prefix(limit))
    }

    static func formatNumber(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
    }
}
