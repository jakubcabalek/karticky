import Foundation

// Co se dá vyčíst z textu naskenované karty (OCR z Vision, řádky shora dolů):
// jméno karty z horního řádku, jazyk z písma a ze slov v typovém řádku.
// Postup rozpoznání je v docs/swiftui-plan.md, část 3 „Jazyk naskenované karty“.

/// Jazyky podle písma na kartě (port `languagesFromScript` ze scanIdentify.ts).
/// Čínské znaky samotné můžou být i japonština.
public func languagesFromScript(_ text: String) -> [String] {
    func has(_ ranges: ClosedRange<UInt32>...) -> Bool {
        text.unicodeScalars.contains { scalar in ranges.contains { $0.contains(scalar.value) } }
    }
    if has(0x3040...0x30FF) { return ["ja"] }
    if has(0xAC00...0xD7AF, 0x1100...0x11FF) { return ["ko"] }
    if has(0x4E00...0x9FFF) { return ["zhs", "zht", "ja"] }
    if has(0x0400...0x04FF) { return ["ru"] }
    return []
}

/// Malá písmena bez diakritiky a interpunkce, jedna mezera mezi slovy: „Ætherflux“ → „aetherflux“,
/// „Ausrüstung“ → „ausrustung“. Na porovnání jmen a slov z OCR.
public func foldScanText(_ text: String) -> String {
    let folded = text
        .replacingOccurrences(of: "Æ", with: "AE").replacingOccurrences(of: "æ", with: "ae")
        .replacingOccurrences(of: "ß", with: "ss")
        .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .lowercased()
    var result = ""
    var space = false
    for scalar in folded.unicodeScalars {
        if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
            if space, !result.isEmpty { result += " " }
            space = false
            result.unicodeScalars.append(scalar)
        } else if scalar == "'" || scalar == "’" {
            continue
        } else {
            space = true
        }
    }
    return result
}

/// Slova typového řádku → jazyky, ve kterých se tak píšou. Slovo sdílené víc jazyky
/// („land“ v angličtině i němčině) váží méně. Klíče jsou po `foldScanText`.
private let typeLineWords: [String: [String]] = {
    let table: [String: [String]] = [
        "en": [
            "creature", "instant", "sorcery", "enchantment", "artifact", "land", "legendary", "basic", "tribal",
            "equipment", "snow", "world", "battle", "kindred", "interrupt", "summon",
        ],
        "de": [
            "kreatur", "spontanzauber", "hexerei", "verzauberung", "artefakt", "land", "legendare", "legendarer",
            "legendares", "standardland", "standard", "ausrustung", "schnee", "stammes", "schlacht", "sippen",
            "unterbrechung", "beschworung", "kreaturenverzauberung", "weltverzauberung", "artefaktkreatur",
        ],
        "it": [
            "creatura", "istantaneo", "stregoneria", "incantesimo", "artefatto", "terra", "leggendaria",
            "leggendario", "base", "equipaggiamento", "neve", "tribale", "battaglia", "affine", "interruzione",
            "evoca", "evocazione",
        ],
        "fr": [
            "creature", "ephemere", "rituel", "enchantement", "artefact", "terrain", "legendaire", "base",
            "equipement", "neige", "tribal", "bataille", "parente", "interruption", "invocation",
        ],
        "es": [
            "criatura", "instantaneo", "conjuro", "encantamiento", "artefacto", "tierra", "legendaria",
            "legendario", "basica", "equipo", "nevada", "tribal", "batalla", "afin", "interrupcion", "invocar",
        ],
        "pt": [
            "criatura", "instantanea", "magica", "feitico", "encantamento", "artefato", "terreno", "lendaria",
            "lendario", "basico", "equipamento", "neve", "tribal", "batalha", "parentesco", "interrupcao",
        ],
    ]
    var words: [String: [String]] = [:]
    for (lang, list) in table.sorted(by: { $0.key < $1.key }) {
        for word in list { words[word, default: []].append(lang) }
    }
    return words
}()

/// Jazyky podle slov typového řádku („Creatura — Elfo“ → it, „Spontanzauber“ → de),
/// nejpravděpodobnější první. Prázdné, když žádné slovo neodpovídá nebo to nerozhodne.
public func languagesFromTypeLine(_ text: String) -> [String] {
    var score: [String: Double] = [:]
    for word in Set(foldScanText(text).split(separator: " ").map(String.init)) {
        guard let langs = typeLineWords[word] else { continue }
        for lang in langs { score[lang, default: 0] += 1 / Double(langs.count) }
    }
    return score.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
}

/// Kandidáti na jméno karty: horní řádky OCR, které vypadají jako jméno (hlavně písmena),
/// bez many vpravo („Fulmine {R}“ → „Fulmine“). Nejpravděpodobnější první.
public func cardNameCandidates(_ lines: [String]) -> [String] {
    var result: [String] = []
    for line in lines.prefix(4) {
        // Mana na konci řádku OCR čte jako čísla, písmena v závorkách nebo samostatná písmena many.
        var words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        while let last = words.last, isManaNoise(last) { words.removeLast() }
        let name = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .,:;-–—|•*"))
        let letters = name.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letters >= 3, Double(letters) / Double(max(1, name.unicodeScalars.count)) >= 0.7 else { continue }
        // Typový řádek („Istantaneo“, „Kreatur — Elf“) jméno není.
        let folded = foldScanText(name).split(separator: " ")
        if folded.allSatisfy({ typeLineWords[String($0)] != nil }) || name.contains("—") { continue }
        if !result.contains(name) { result.append(name) }
        if result.count == 2 { break }
    }
    return result
}

private func isManaNoise(_ word: String) -> Bool {
    let stripped = word.trimmingCharacters(in: CharacterSet(charactersIn: "{}()[]®©"))
    if stripped.isEmpty { return true }
    if stripped.allSatisfy(\.isNumber) { return true }
    // „G“, „2G“, „WU“, „XRR“: jen symboly many
    return stripped.count <= 4 && stripped.uppercased() == stripped && stripped.allSatisfy { "WUBRGCX0123456789".contains($0) }
}

/// Podobnost dvou jmen 0…1 (Levenshtein po `foldScanText`). OCR plete pár písmen, proto ne rovnost.
public func nameSimilarity(_ lhs: String, _ rhs: String) -> Double {
    let a = Array(foldScanText(lhs)), b = Array(foldScanText(rhs))
    if a.isEmpty || b.isEmpty { return a == b ? 1 : 0 }
    if a == b { return 1 }
    var previous = Array(0...b.count)
    for i in 1...a.count {
        var current = [i] + Array(repeating: 0, count: b.count)
        for j in 1...b.count {
            current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
        }
        previous = current
    }
    return 1 - Double(previous[b.count]) / Double(max(a.count, b.count))
}

/// Jak dobře jméno z OCR sedí na printing: na vytištěné (přeložené) jméno, nebo anglické.
/// U oboustranných karet stačí jedna strana („Delver of Secrets // Insectile Aberration“).
public func nameMatch(_ ocrName: String, _ card: CardPrinting) -> Double {
    var names = [card.name] + card.name.components(separatedBy: " // ")
    if let printed = card.printedName {
        names += [printed] + printed.components(separatedBy: " // ")
    }
    return names.map { nameSimilarity(ocrName, $0) }.max() ?? 0
}

/// Printing v prvním chtěném jazyce, který existuje (pořadí `printings` = nejnovější první);
/// angličtina jako záloha (port `choosePrinting` ze scanIdentify.ts).
public func choosePrinting(_ printings: [CardPrinting], _ languages: [String]) -> CardPrinting? {
    for lang in languages + ["en"] {
        if let found = printings.first(where: { $0.lang == lang }) { return found }
    }
    return printings.first
}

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
