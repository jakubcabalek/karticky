import Foundation

// Jazyky karet (kódy Scryfallu: en, it, de, zhs …) na jednom místě: česká jména pro aplikaci,
// anglická jména pro export a čtení jazyka z textu jiných aplikací.

/// Česká jména jazyků Scryfallu.
public func czechLanguageName(_ code: String) -> String {
    switch code {
    case "en": "Angličtina"
    case "de": "Němčina"
    case "it": "Italština"
    case "fr": "Francouzština"
    case "es": "Španělština"
    case "pt": "Portugalština"
    case "ja": "Japonština"
    case "ko": "Korejština"
    case "ru": "Ruština"
    case "zhs": "Čínština (zjednodušená)"
    case "zht": "Čínština (tradiční)"
    case "ph": "Phyrexianština"
    default: code.uppercased()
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

/// Jazyk z textu jiné aplikace („Italian“, „IT“, „Deutsch“, „it“) → kód Scryfallu.
public func parseLanguage(_ text: String) -> String? {
    let key = text.trimmingCharacters(in: .whitespaces).lowercased()
    guard !key.isEmpty else { return nil }
    let names: [String: String] = [
        "english": "en", "italian": "it", "italiano": "it", "german": "de", "deutsch": "de", "french": "fr",
        "français": "fr", "francais": "fr", "spanish": "es", "español": "es", "espanol": "es", "portuguese": "pt",
        "português": "pt", "portugues": "pt", "japanese": "ja", "korean": "ko", "russian": "ru",
        "chinese simplified": "zhs", "simplified chinese": "zhs", "chinese traditional": "zht",
        "traditional chinese": "zht", "chinese": "zhs", "phyrexian": "ph", "latin": "la", "hebrew": "he",
        "arabic": "ar", "sanskrit": "sa", "ancient greek": "grc", "quenya": "qya",
        "jp": "ja", "kr": "ko", "cs": "zhs", "ct": "zht", "zh-cn": "zhs", "zh-tw": "zht", "zh_cn": "zhs", "zh_tw": "zht",
        "sp": "es", "ge": "de", "fra": "fr", "ita": "it", "deu": "de", "ger": "de", "eng": "en"
    ]
    if let code = names[key] { return code }
    let codes: Set = ["en", "it", "de", "fr", "es", "pt", "ja", "ko", "ru", "zhs", "zht", "ph", "la", "he", "ar", "sa", "grc", "qya"]
    return codes.contains(key) ? key : nil
}

/// Anglické jméno jazyka pro export do jiných aplikací; neznámý kód je „English“.
func englishLanguageName(_ code: String) -> String {
    let names = [
        "en": "English", "it": "Italian", "de": "German", "fr": "French", "es": "Spanish", "pt": "Portuguese",
        "ja": "Japanese", "ko": "Korean", "ru": "Russian", "zhs": "Chinese Simplified", "zht": "Chinese Traditional",
        "ph": "Phyrexian"
    ]
    return names[code] ?? "English"
}
