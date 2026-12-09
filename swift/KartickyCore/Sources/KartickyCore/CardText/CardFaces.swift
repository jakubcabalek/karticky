import Foundation

/// Text karty po stranách: jméno, typový řádek a text pravidel.
public struct CardFaceText: Hashable, Sendable {
    public var name: String
    public var typeLine: String
    public var text: String

    public init(name: String, typeLine: String, text: String) {
        self.name = name
        self.typeLine = typeLine
        self.text = text
    }
}

/// Text karty anglicky (Oracle text) a tak, jak je vytištěný v jejím jazyce (italsky, německy …),
/// ze Scryfallu (`/cards/{id}`: `oracle_text`, `printed_name`, `printed_type_line`, `printed_text`).
public struct CardFaces: Hashable, Sendable {
    public var lang: String
    public var english: [CardFaceText]
    /// U anglických karet stejné jako `english`. Kde Scryfall vytištěný text nemá, je tu anglický.
    public var printed: [CardFaceText]

    public init(lang: String, english: [CardFaceText], printed: [CardFaceText]) {
        self.lang = lang
        self.english = english
        self.printed = printed
    }

    /// Ze Scryfall JSON jedné karty. `nil`, když karta nemá jméno ani text.
    public static func parse(_ card: JSONValue) -> CardFaces? {
        let lang = card["lang"]?.stringValue ?? "en"
        let sides = card["card_faces"]?.arrayValue.flatMap { $0.isEmpty ? nil : $0 } ?? [card]
        func value(_ side: JSONValue, _ key: String) -> String {
            let own = side[key]?.stringValue ?? ""
            if !own.isEmpty || sides.count > 1 { return own }
            return card[key]?.stringValue ?? ""
        }
        func printedValue(_ side: JSONValue, _ printed: String, _ oracle: String) -> String {
            let text = value(side, printed)
            return text.isEmpty ? value(side, oracle) : text
        }
        let english = sides.map { CardFaceText(name: value($0, "name"), typeLine: value($0, "type_line"), text: value($0, "oracle_text")) }
        let printed = lang == "en" ? english : sides.map {
            CardFaceText(
                name: printedValue($0, "printed_name", "name"),
                typeLine: printedValue($0, "printed_type_line", "type_line"),
                text: printedValue($0, "printed_text", "oracle_text")
            )
        }
        guard english.contains(where: { !$0.name.isEmpty || !$0.text.isEmpty }) else { return nil }
        return CardFaces(lang: lang, english: english, printed: printed)
    }

    /// Bez sítě: anglický text z uložené karty (u víc stran spojený přes „//“ jako v cardData.ts).
    public static func offline(_ card: CardPrinting) -> CardFaces {
        let english = [CardFaceText(name: card.name, typeLine: card.typeLine, text: card.oracleText ?? "")]
        let printed = card.lang == "en" ? english : [CardFaceText(name: card.printedName ?? card.name, typeLine: card.typeLine, text: card.oracleText ?? "")]
        return CardFaces(lang: card.lang, english: english, printed: printed)
    }
}

/// Jazyky karet ze Scryfallu česky, pro přepínač „Anglicky / Italsky“.
public enum CardLanguage {
    private static let adverbs: [String: String] = [
        "en": "Anglicky", "de": "Německy", "it": "Italsky", "fr": "Francouzsky", "es": "Španělsky",
        "pt": "Portugalsky", "ja": "Japonsky", "ko": "Korejsky", "ru": "Rusky", "zhs": "Čínsky", "zht": "Čínsky",
        "he": "Hebrejsky", "la": "Latinsky", "grc": "Starořecky", "ar": "Arabsky", "sa": "Sanskrtem", "ph": "Phyrexijsky",
    ]

    /// „it“ → „Italsky“; neznámý kód velkými písmeny.
    public static func adverb(_ lang: String) -> String {
        adverbs[lang.lowercased()] ?? lang.uppercased()
    }
}

/// Upřesnění pravidel ke kartě ze Scryfallu (`/cards/{id}/rulings`), anglicky jako na Gatherer.
public struct CardRuling: Hashable, Sendable {
    public var date: String
    public var text: String

    public init(date: String, text: String) {
        self.date = date
        self.text = text
    }

    /// Ze Scryfall seznamu `{"data": [{"published_at", "comment"}]}`; nejstarší první, prázdné vynechá.
    public static func parse(_ list: JSONValue) -> [CardRuling] {
        (list["data"]?.arrayValue ?? []).compactMap { item in
            guard let text = item["comment"]?.stringValue, !text.isEmpty else { return nil }
            return CardRuling(date: item["published_at"]?.stringValue ?? "", text: text)
        }
        .enumerated()
        .sorted { $0.element.date != $1.element.date ? $0.element.date < $1.element.date : $0.offset < $1.offset }
        .map(\.element)
    }

    /// „2024-11-08“ → „8. 11. 2024“.
    public var czechDate: String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return date }
        return "\(parts[2]). \(parts[1]). \(parts[0])"
    }
}
