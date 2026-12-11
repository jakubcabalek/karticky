import Foundation

// Efekty „do konce tahu“ z Modern fronty (`docs/modern-fronta.tsv`): oživení permanentu (manlandy, keyruny),
// „target creature can't block this turn“, „~ gets +N/-N“, „it gets +N/+N“ ve spouštěči karty samé a
// „until end of turn, target creature gets …“ s úvodem na začátku věty.
// Čte se jen celá věta přesně v těchhle tvarech; cokoli navíc (podmínka, „for each“, schopnost v uvozovkách)
// nechá větu nepřečtenou, aby engine nehrál kartu jinak, než je napsaná.

private enum ThemePatterns {
    /// „Until end of turn, ~ becomes a 4/4 white and blue Elemental creature with flying and vigilance. It's still a land.“
    /// „Until end of turn, ~ becomes a 2/1 blue and red Elemental artifact creature.“ (keyruny)
    static let animate = Rx(
        #"^(?:until end of turn, )?~ becomes an? (\d+)/(\d+) ([a-z ]*?)creature(?: with ([a-z, ]+?))?(?: until end of turn)?\.(?: it's still a land\.)?(?: it can't be blocked this turn\.)?$"#
    )
    static let selfTrigger = Rx(#"^(?:when|whenever) ~ (?:attacks|blocks|becomes blocked|blocks or becomes blocked|enters), it gets \+(\d+)/\+(\d+) until end of turn\.?$"#)
    static let selfMinus = Rx(#"^~ gets \+(\d+)/-(\d+) until end of turn\.?$"#)
    static let cantBlock = Rx(#"^target creature can't block this turn\.?$"#)
    static let leadingUntil = Rx(#"^until end of turn, (?:up to one )?target creature gets \+(\d+)/\+(\d+)(?: and gains ([a-z, ]+?))?\.?$"#)
}

/// Efekty vět z tématu „do konce tahu“; `nil` = věta sem nepatří (čte ji zbytek gramatiky).
func themeEffects(_ text: String) -> [Effect]? {
    // Spouštěč: efekty jsou za první čárkou, hlava zůstává pro `store(trigger:)`.
    let body: String
    if text.hasPrefix("when"), let comma = text.range(of: ", ") {
        body = String(text[comma.upperBound...])
    } else {
        body = text
    }
    if let match = ThemePatterns.selfTrigger.first(text) {
        return [.pumpSelf(power: .fixed(Int(match[1]) ?? 0), toughness: .fixed(Int(match[2]) ?? 0), keywords: [])]
    }
    if let match = ThemePatterns.animate.first(body) {
        let keywords = Abilities.parse(match[4])
        // Schopnost, kterou engine nezná („with ward {3}“ apod.), by se ztratila: taková věta zůstane nepřečtená.
        let known = match[4].split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
            .filter { !["and", ""].contains($0) }
        let listed = Abilities.names.map(\.0).joined(separator: " ")
        guard known.allSatisfy({ listed.contains($0) }) else { return nil }
        var granted = keywords
        if body.contains("it can't be blocked this turn") { granted.insert(.unblockable) }
        return [.animate(power: Int(match[1]) ?? 0, toughness: Int(match[2]) ?? 0, keywords: granted)]
    }
    if let match = ThemePatterns.selfMinus.first(body) {
        return [.pumpSelf(power: .fixed(Int(match[1]) ?? 0), toughness: .fixed(-(Int(match[2]) ?? 0)), keywords: [])]
    }
    if ThemePatterns.cantBlock.matches(body) {
        return [.cantBlock]
    }
    if let match = ThemePatterns.leadingUntil.first(body) {
        let keywords = Abilities.parse(match[3])
        if !match[3].isEmpty && keywords.isEmpty { return nil }
        return [.pump(power: .fixed(Int(match[1]) ?? 0), toughness: .fixed(Int(match[2]) ?? 0), keywords: keywords)]
    }
    return nil
}

/// Stav permanentu před oživením (vrátí se na konci tahu).
struct Animation: Hashable, Sendable {
    var types: CardTypes
    var basePower: Int
    var baseToughness: Int
    var baseKeywords: Abilities
}

extension EngineGame {
    /// „~ becomes a N/N … creature until end of turn“: permanent je do konce tahu bytost s daným tělem.
    func animate(_ id: Int, power: Int, toughness: Int, keywords: Abilities) {
        guard let index = index(of: id) else { return }
        let permanent = battlefield[index]
        if permanent.animation == nil {
            battlefield[index].animation = Animation(
                types: permanent.types, basePower: permanent.basePower, baseToughness: permanent.baseToughness, baseKeywords: permanent.baseKeywords
            )
        }
        battlefield[index].types.insert(.creature)
        battlefield[index].basePower = power
        battlefield[index].baseToughness = toughness
        battlefield[index].baseKeywords.formUnion(keywords)
        refreshStatics()
    }

    /// Konec tahu: oživené permanenty se vrátí do původní podoby a „can't block“ vyprší.
    func endThemeEffects() {
        for index in battlefield.indices {
            battlefield[index].cantBlock = false
            guard let animation = battlefield[index].animation else { continue }
            battlefield[index].types = animation.types
            battlefield[index].basePower = animation.basePower
            battlefield[index].baseToughness = animation.baseToughness
            battlefield[index].baseKeywords = animation.baseKeywords
            battlefield[index].animation = nil
        }
    }

    /// „Target creature can't block this turn“: nejsilnější soupeřův bytost, která by mohla blokovat.
    func applyCantBlock(_ seat: Int) {
        let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped && !$0.cantBlock }
        guard let best = blockers.max(by: { threat($0) < threat($1) }), let index = index(of: best.id) else { return }
        battlefield[index].cantBlock = true
    }

    /// Platba bez many ze zdroje samého (manland se nesmí klepnout na vlastní oživení).
    func withoutSource(_ id: Int, _ body: () -> Bool) -> Bool {
        guard let index = index(of: id), !battlefield[index].tapped else { return body() }
        battlefield[index].tapped = true
        let result = body()
        if let after = self.index(of: id) { battlefield[after].tapped = false }
        return result
    }

    /// Oživení se vyplatí jen před bojem a jen permanentu, který může útočit (manland, který není „nemocný“).
    func animateValue(_ source: Permanent, power: Int) -> Double? {
        guard !source.isCreature, !source.sick, !source.tapped, power > 0 else { return nil }
        return 20 + 6 * Double(power)
    }
}
