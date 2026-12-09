import Foundation

/// Český překlad karty a vysvětlení „Co dělá“ z funkce `functions/api/card-text`
/// (Claude z anglického Oracle textu, jednou pro každou kartu pro všechny).
public struct CardText: Codable, Hashable, Sendable {
    public struct Face: Codable, Hashable, Sendable {
        public var name: String
        public var nameCs: String
        public var typeLine: String
        public var typeLineCs: String
        public var oracleText: String
        public var textCs: String

        public init(name: String, nameCs: String, typeLine: String, typeLineCs: String, oracleText: String, textCs: String) {
            self.name = name
            self.nameCs = nameCs
            self.typeLine = typeLine
            self.typeLineCs = typeLineCs
            self.oracleText = oracleText
            self.textCs = textCs
        }
    }

    public var oracleId: String
    public var name: String
    public var nameCs: String
    public var faces: [Face]
    public var explanation: String
    /// Vždy `true`: u překladu se ukazuje „Překlad strojový, může být nepřesný“.
    public var machineTranslated: Bool
    public var model: String?
    public var promptVersion: Int
    public var createdAt: String?

    public init(
        oracleId: String, name: String, nameCs: String, faces: [Face], explanation: String,
        machineTranslated: Bool = true, model: String? = nil, promptVersion: Int = CardText.promptVersion, createdAt: String? = nil
    ) {
        self.oracleId = oracleId
        self.name = name
        self.nameCs = nameCs
        self.faces = faces
        self.explanation = explanation
        self.machineTranslated = machineTranslated
        self.model = model
        self.promptVersion = promptVersion
        self.createdAt = createdAt
    }

    /// Stejné číslo jako `PROMPT_VERSION` ve `functions/api/card-text.js`. Uložený překlad se starší
    /// verzí aplikace načte znovu ze serveru.
    public static let promptVersion = 1

    /// `GET <base>/api/card-text?oracleId=…`, nebo `nil`, když oracle id není UUID.
    public static func url(base: URL, oracleId: String) -> URL? {
        guard UUID(uuidString: oracleId) != nil else { return nil }
        var components = URLComponents(url: base.appending(path: "api/card-text"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "oracleId", value: oracleId.lowercased())]
        return components?.url
    }

    /// Jméno pro titulek detailu: „česky „Blesk““ se ukáže, jen když se liší od originálu.
    public var czechNameIfDifferent: String? {
        nameCs.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame ? nil : nameCs
    }
}

/// Text karty tak, jak je vytištěný v jejím jazyce (italsky, německy …), ze Scryfallu
/// (`printed_name`, `printed_type_line`, `printed_text`). U anglických karet Oracle text.
public struct PrintedText: Hashable, Sendable {
    public struct Face: Hashable, Sendable {
        public var name: String
        public var typeLine: String
        public var text: String
    }

    public var lang: String
    public var faces: [Face]

    /// Ze Scryfall JSON jedné karty (`/cards/{id}`). `nil`, když karta nemá žádný text.
    public static func parse(_ card: JSONValue) -> PrintedText? {
        let lang = card["lang"]?.stringValue ?? "en"
        let english = lang == "en"
        func face(_ value: JSONValue, fallback: JSONValue?) -> Face {
            func pick(_ printed: String, _ oracle: String) -> String {
                let candidates = english ? [oracle, printed] : [printed, oracle]
                for key in candidates {
                    if let text = value[key]?.stringValue ?? fallback?[key]?.stringValue, !text.isEmpty { return text }
                }
                return ""
            }
            return Face(name: pick("printed_name", "name"), typeLine: pick("printed_type_line", "type_line"), text: pick("printed_text", "oracle_text"))
        }
        let faces: [Face]
        if let cardFaces = card["card_faces"]?.arrayValue, !cardFaces.isEmpty {
            faces = cardFaces.map { face($0, fallback: nil) }
        } else {
            faces = [face(card, fallback: nil)]
        }
        guard faces.contains(where: { !$0.name.isEmpty || !$0.text.isEmpty }) else { return nil }
        return PrintedText(lang: lang, faces: faces)
    }
}

/// Jazyky karet ze Scryfallu česky, pro přepínač „Česky / Italsky“.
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
