import Foundation

// „Jak karta funguje“: rozbor anglického Oracle textu po řádcích bez AI a bez sítě.
// Každý řádek dostane druh schopnosti (spouštěná, aktivovaná, stálá …) a české shrnutí toho,
// kdy a za kolik funguje. Samotný efekt se nepřekládá (to by bez AI bylo nepřesné), jen se
// srozumitelně řekne, jak se schopnost používá. Klíčová slova vysvětluje `explainCard`.

public enum AbilityKind: String, Hashable, Sendable {
    case keywords, triggered, activated, loyalty, chapter, additionalCost, mode, spell, staticAbility
}

public struct AbilityLine: Hashable, Sendable {
    public var kind: AbilityKind
    /// Česky: „Spouštěná schopnost“, „Aktivovaná schopnost“ …
    public var title: String
    /// Česky: kdy a jak schopnost funguje.
    public var summary: String
    /// Anglický řádek Oracle textu, ke kterému shrnutí patří.
    public var text: String
}

public struct AbilityGuide: Hashable, Sendable {
    /// Co znamená typ karty („Instant: můžeš ho zahrát kdykoli …“), nebo `nil`.
    public var typeNote: String?
    public var lines: [AbilityLine]

    public var isEmpty: Bool { typeNote == nil && lines.isEmpty }
}

public extension CardPrinting {
    /// „Jak karta funguje“ pro tuto kartu.
    var abilityGuide: AbilityGuide {
        describeAbilities(name: name, typeLine: typeLine, oracleText: oracleText, keywords: keywords)
    }
}

/// Rozbor Oracle textu: poznámka k typu karty a jeden záznam na každý řádek se schopností.
public func describeAbilities(name: String, typeLine: String, oracleText: String?, keywords: [String]) -> AbilityGuide {
    let isSpell = typeLine.contains("Instant") || typeLine.contains("Sorcery")
    let lines = (oracleText ?? "")
        .components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && $0 != "//" && !$0.hasPrefix("(") }
        .map { describeLine($0, name: name, isSpell: isSpell, keywords: keywords) }
    return AbilityGuide(typeNote: typeNote(typeLine), lines: lines)
}

// MARK: - Typ karty

private func typeNote(_ typeLine: String) -> String? {
    let front = typeLine.components(separatedBy: " // ").first ?? typeLine
    let main = front.components(separatedBy: " — ").first ?? front
    let sub = front.components(separatedBy: " — ").dropFirst().first ?? ""
    if main.contains("Instant") {
        return "Instant: můžeš ho zahrát kdykoli, i v tahu soupeře nebo v reakci na jiné kouzlo. Udělá, co je napsané, a jde do hřbitova."
    }
    if main.contains("Sorcery") {
        return "Sorcery: zahraješ ho jen ve svém tahu v hlavní fázi, když je prázdný stack. Udělá, co je napsané, a jde do hřbitova."
    }
    if main.contains("Battle") {
        return "Bitva: přijde k soupeři s žetony obrany. Když na ni útočíš a sundáš jí poslední žeton, otočíš ji a dostaneš odměnu."
    }
    if main.contains("Planeswalker") {
        return "Planeswalker: zůstane na bojišti jako spojenec. Jednou za tvůj tah (jako sorcery) použiješ jednu jeho schopnost věrnosti. "
            + "Soupeři na něj můžou útočit; poškození mu bere žetony věrnosti."
    }
    if sub.contains("Saga") {
        return "Sága: při příchodu a pak na začátku každé tvé hlavní fáze dostane žeton kapitoly a proběhne kapitola s tím číslem. "
            + "Po poslední kapitole se obětuje."
    }
    if sub.contains("Aura") {
        return "Aura: při zahrání ji připojíš k tomu, co je za slovem Enchant. Když to zmizí, jde aura do hřbitova."
    }
    if sub.contains("Equipment") {
        return "Vybavení: zůstává na bojišti. Za cenu equip ho připojíš ke svému tvorovi (jen ve svém tahu jako sorcery)."
    }
    if sub.contains("Vehicle") {
        return "Vozidlo: není tvor, dokud ho neosádkuješ (crew): tapni tvory s celkovou silou aspoň N a do konce kola z něj je tvor."
    }
    if main.contains("Creature") {
        return "Tvor: zahraješ ho ve svém tahu v hlavní fázi. Útočit a tapat ({T}) může až od tvého dalšího tahu (pokud nemá haste)."
    }
    if main.contains("Land") {
        return "Země: ve svém tahu můžeš zahrát jednu zemi. Nepočítá se jako kouzlo, nejde zrušit."
    }
    if main.contains("Artifact") || main.contains("Enchantment") {
        return "Zahraješ ho ve svém tahu v hlavní fázi a zůstane na bojišti; jeho schopnosti platí, dokud tam je."
    }
    return nil
}

// MARK: - Řádky

private func describeLine(_ line: String, name: String, isSpell: Bool, keywords: [String]) -> AbilityLine {
    // „Landfall — Whenever …“: slovo schopnosti nemá vlastní pravidla, rozhoduje text za pomlčkou.
    var body = line
    if let dash = line.range(of: " — "), !line[..<dash.lowerBound].contains(":"), !isChapter(line) {
        let prefix = line[..<dash.lowerBound]
        if prefix.split(separator: " ").count <= 4 { body = String(line[dash.upperBound...]) }
    }
    let normalized = replacingName(body, name: name)

    if line.hasPrefix("•") {
        return AbilityLine(kind: .mode, title: "Možnost", summary: "Jedna z možností, ze kterých vybíráš podle řádku nad nimi.", text: line)
    }
    if isKeywordLine(body, keywords: keywords) {
        return AbilityLine(kind: .keywords, title: "Klíčová slova", summary: "Vysvětlení najdeš níž v „Co karta umí“.", text: line)
    }
    if isChapter(line) {
        return AbilityLine(
            kind: .chapter, title: "Kapitola ságy",
            summary: "Proběhne, když sága dostane žeton kapitoly s tímto číslem.", text: line
        )
    }
    if let loyalty = loyaltyCost(body) {
        return AbilityLine(kind: .loyalty, title: "Schopnost věrnosti", summary: loyalty, text: line)
    }
    if normalized.hasPrefix("As an additional cost to cast") {
        return AbilityLine(
            kind: .additionalCost, title: "Dodatečná cena",
            summary: "Při zahrání musíš kromě many zaplatit i tohle, jinak kouzlo zahrát nejde.", text: line
        )
    }
    if let trigger = triggerSummary(normalized) {
        return AbilityLine(kind: .triggered, title: "Spouštěná schopnost", summary: trigger, text: line)
    }
    if let activated = activatedSummary(normalized) {
        return AbilityLine(kind: .activated, title: "Aktivovaná schopnost", summary: activated, text: line)
    }
    if isSpell {
        return AbilityLine(kind: .spell, title: "Efekt kouzla", summary: "Stane se, když se kouzlo vyřeší.", text: line)
    }
    return AbilityLine(kind: .staticAbility, title: "Stálá schopnost", summary: staticSummary(normalized), text: line)
}

/// Jméno karty (i krátké jméno legendy před čárkou) → „~“, ať jde poznat „tahle karta“.
private func replacingName(_ text: String, name: String) -> String {
    var result = text
    for face in name.components(separatedBy: " // ") where !face.isEmpty {
        result = result.replacingOccurrences(of: face, with: "~")
        if let short = face.components(separatedBy: ",").first, short != face, short.count > 2 {
            result = result.replacingOccurrences(of: short, with: "~")
        }
    }
    return result
}

private func isKeywordLine(_ line: String, keywords: [String]) -> Bool {
    guard !keywords.isEmpty, !line.contains(": ") else { return false }
    let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
    guard !parts.isEmpty else { return false }
    let known = keywords.map { $0.lowercased() }
    return parts.allSatisfy { part in
        known.contains { part == $0 || part.hasPrefix($0 + " ") || part.hasPrefix($0 + "—") }
    }
}

private func isChapter(_ line: String) -> Bool {
    line.range(of: #"^[IVX]+(, [IVX]+)* — "#, options: .regularExpression) != nil
}

/// „+1: …“, „−2: …“, „0: …“ (Oracle používá znak U+2212).
private func loyaltyCost(_ line: String) -> String? {
    guard let match = line.range(of: #"^([+−-]?)(\d+|X): "#, options: .regularExpression) else { return nil }
    let cost = line[match].dropLast(2)
    let amount = cost.trimmingCharacters(in: CharacterSet(charactersIn: "+−-"))
    let when = "Jednou za tvůj tah, jen jako sorcery"
    if cost.hasPrefix("+") { return "\(when): přidej \(amount) \(counters(amount)) věrnosti a stane se, co je za dvojtečkou." }
    if cost.hasPrefix("−") || cost.hasPrefix("-") {
        return "\(when): odeber \(amount) \(counters(amount)) věrnosti (víc, než má, nejde) a stane se, co je za dvojtečkou."
    }
    return "\(when): bez změny věrnosti se stane, co je za dvojtečkou."
}

private func counters(_ amount: String) -> String {
    // Text, který není číslo („X“), je „žetonů“.
    czechPlural(Int(amount) ?? 0, "žeton", "žetony", "žetonů")
}

// MARK: - Spouštěné schopnosti

private let triggerStarts: [(prefix: String, czech: String)] = [
    ("At the beginning of your upkeep", "na začátku tvé údržby"),
    ("At the beginning of each upkeep", "na začátku údržby každého hráče"),
    ("At the beginning of each opponent's upkeep", "na začátku údržby každého soupeře"),
    ("At the beginning of your end step", "na konci tvého tahu"),
    ("At the beginning of each end step", "na konci každého tahu"),
    ("At the beginning of combat on your turn", "na začátku boje ve tvém tahu"),
    ("At the beginning of your draw step", "na začátku tvého kroku líznutí"),
    ("At the beginning of your precombat main phase", "na začátku tvé první hlavní fáze"),
    ("At the beginning of your first main phase", "na začátku tvé první hlavní fáze"),
    ("At end of combat", "na konci boje"),
]

private let triggerEvents: [(english: String, czech: String)] = [
    ("deals combat damage to a player", "způsobí bojové poškození hráči"),
    ("deals combat damage to an opponent", "způsobí bojové poškození soupeři"),
    ("deals damage", "způsobí poškození"),
    ("enters or attacks", "přijde na bojiště nebo útočí"),
    ("enters", "přijde na bojiště"),
    ("leaves the battlefield", "opustí bojiště"),
    ("dies", "zemře"),
    ("attacks", "útočí"),
    ("blocks", "blokuje"),
    ("becomes blocked", "je zablokován"),
    ("becomes the target", "se stane cílem kouzla nebo schopnosti"),
    ("becomes tapped", "se tapne"),
    ("is turned face up", "se otočí lícem nahoru"),
    ("cast your first spell", "zahraješ první kouzlo v tahu"),
    ("cast a noncreature spell", "zahraješ kouzlo, které není tvor"),
    ("cast a creature spell", "zahraješ tvora"),
    ("cast an instant or sorcery spell", "zahraješ instant nebo sorcery"),
    ("an opponent casts", "soupeř zahraje kouzlo"),
    ("casts a spell", "někdo zahraje kouzlo"),
    ("cast a spell", "zahraješ kouzlo"),
    ("cast this spell", "tohle kouzlo zahraješ"),
    ("cast ~", "tohle kouzlo zahraješ"),
    ("gain life", "získáš životy"),
    ("lose life", "ztratíš životy"),
    ("draw a card", "si lízneš kartu"),
    ("draw your second card", "si lízneš druhou kartu v tahu"),
    ("discards a card", "někdo odhodí kartu"),
    ("sacrifice", "obětuješ permanent"),
    ("is put into a graveyard", "jde do hřbitova"),
    ("are put into a graveyard", "jdou do hřbitova"),
    ("create a token", "vytvoříš žeton"),
    ("counters are put on", "dostane žetony"),
    ("a land you control enters", "ti přijde země"),
    ("an opponent", "soupeř"),
]

private let triggerSubjects: [(english: String, czech: String)] = [
    ("~", "tahle karta"),
    ("this creature", "tahle karta"),
    ("this artifact", "tahle karta"),
    ("this enchantment", "tahle karta"),
    ("this land", "tahle karta"),
    ("this permanent", "tahle karta"),
    ("equipped creature", "vybavený tvor"),
    ("enchanted creature", "očarovaný tvor"),
    ("another creature you control", "jiný tvůj tvor"),
    ("another creature", "jiný tvor"),
    ("a creature you control", "tvůj tvor"),
    ("one or more creatures you control", "tvoji tvorové"),
    ("a creature an opponent controls", "soupeřův tvor"),
    ("a creature", "nějaký tvor"),
    ("a land you control", "tvoje země"),
    ("a land", "země"),
    ("an artifact", "artefakt"),
    ("an enchantment", "očarování"),
    ("a player", "hráč"),
    ("you", "ty"),
]

private func triggerSummary(_ line: String) -> String? {
    let lower = line.lowercased()
    guard lower.hasPrefix("when ") || lower.hasPrefix("whenever ") || lower.hasPrefix("at ") else { return nil }
    let condition = line.components(separatedBy: ",").first ?? line
    let conditionLower = condition.lowercased()
    let tail = "Spustí se sama, nic neplatíš; pak se stane, co je za čárkou."

    if let start = triggerStarts.first(where: { lower.hasPrefix($0.prefix.lowercased()) }) {
        return "Proběhne \(start.czech). \(tail)"
    }
    let opener = lower.hasPrefix("whenever ") ? "Kdykoli" : "Když"
    // Podmět je hned za „When“/„Whenever“: „Whenever another creature you control dies“.
    let afterOpener = conditionLower.drop { $0 != " " }.dropFirst()
    let event = triggerEvents.first { conditionLower.contains($0.english.lowercased()) }
    let subject = triggerSubjects.first { afterOpener.hasPrefix($0.english.lowercased() + " ") }
    guard let event else { return "\(opener) nastane podmínka před čárkou. \(tail)" }
    let impersonal = event.czech.hasPrefix("někdo") || event.czech.hasPrefix("soupeř")
    guard let subject, subject.czech != "ty", !impersonal else {
        return "\(opener) \(event.czech): \(tail.lowercasedFirst)"
    }
    return "\(opener) \(subject.czech) \(event.czech): \(tail.lowercasedFirst)"
}

// MARK: - Aktivované schopnosti

private func activatedSummary(_ line: String) -> String? {
    guard let colon = line.range(of: ": "), !line.hasPrefix("\"") else { return nil }
    let cost = String(line[..<colon.lowerBound])
    // Cena je krátká a nemá v sobě větu („Equip {2}“, „{T}, Sacrifice ~“); delší text je jiný druh řádku.
    guard cost.count <= 80, !cost.lowercased().hasPrefix("when"), !cost.contains(". ") else { return nil }
    let parts = splitCost(cost).map(costPart)
    var summary = "Použiješ ji, kdy chceš (i v tahu soupeře), když zaplatíš: \(parts.joined(separator: ", "))."
    let rest = line[colon.upperBound...]
    if rest.contains("Activate only as a sorcery") {
        summary = "Použiješ ji jen ve svém tahu, když je prázdný stack (jako sorcery), když zaplatíš: \(parts.joined(separator: ", "))."
    }
    if rest.contains("Activate only once each turn") { summary += " Jen jednou za tah." }
    if cost.hasPrefix("Equip") { summary = "Vybavení: \(summary)" }
    return summary
}

/// „{1}{G}, {T}, Sacrifice ~“ → [„{1}{G}“, „{T}“, „Sacrifice ~“] (čárky uvnitř slov nechá).
private func splitCost(_ cost: String) -> [String] {
    cost.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

private func costPart(_ part: String) -> String {
    let lower = part.lowercased()
    if part == "{T}" { return "tapni ji ({T})" }
    if part == "{Q}" { return "odtapni ji ({Q})" }
    if part.range(of: #"^(\{[^}]+\})+$"#, options: .regularExpression) != nil { return "manu \(part)" }
    if lower.hasPrefix("equip ") { return "manu \(part.dropFirst(6))" }
    if lower.hasPrefix("sacrifice ~") || lower.hasPrefix("sacrifice this") { return "obětuj ji" }
    if lower.hasPrefix("sacrifice ") { return "obětuj \(part.dropFirst(10))" }
    if lower.hasPrefix("discard a card") { return "odhoď kartu" }
    if lower.hasPrefix("discard your hand") { return "odhoď celou ruku" }
    if lower.hasPrefix("discard ") { return "odhoď \(part.dropFirst(8))" }
    if lower.hasPrefix("pay "), lower.hasSuffix(" life") { return "zaplať \(part.dropFirst(4).dropLast(5)) životů" }
    if lower.hasPrefix("exile ~") || lower.hasPrefix("exile this card") { return "vyhosti ji" }
    if lower.hasPrefix("exile ") { return "vyhosti \(part.dropFirst(6))" }
    if lower.hasPrefix("remove ") { return "odeber \(part.dropFirst(7))" }
    if lower.hasPrefix("tap an untapped") || lower.hasPrefix("tap ") { return "tapni \(part.dropFirst(4))" }
    if lower.hasPrefix("return ") { return "vrať \(part.dropFirst(7))" }
    return part
}

// MARK: - Stálé schopnosti

private func staticSummary(_ line: String) -> String {
    let lower = line.lowercased()
    if lower.hasPrefix("equipped creature") { return "Platí pro tvora, ke kterému je vybavení připojené." }
    if lower.hasPrefix("enchanted ") { return "Platí pro to, k čemu je aura připojená." }
    if lower.hasPrefix("enchant ") { return "Říká, k čemu aura při zahrání připojíš." }
    if lower.hasPrefix("this spell costs") || lower.contains("spells you cast cost") || lower.contains("spells cost") {
        return "Mění cenu kouzel. Platí pořád, dokud to text dovolí."
    }
    if lower.hasPrefix("you may cast") || lower.hasPrefix("you may play") { return "Dává ti možnost navíc; nemusíš ji využít." }
    if lower.hasPrefix("~ can't be countered") || lower.hasPrefix("this spell can't be countered") {
        return "Kouzlo nejde zrušit (counter)."
    }
    if lower.hasPrefix("~ enters tapped") || lower.hasPrefix("this land enters tapped") || lower.hasPrefix("this creature enters tapped") {
        return "Přijde na bojiště tapnutá, takže ji v tom kole nepoužiješ."
    }
    return "Platí pořád, dokud je karta na bojišti. Nic se neaktivuje ani nespouští."
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
