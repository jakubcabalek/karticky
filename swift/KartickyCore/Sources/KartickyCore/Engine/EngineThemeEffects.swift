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
    /// Act of Treason a spol.: „gain control of target creature until end of turn. untap that creature. it gains haste until end of turn.“
    static let threaten = Rx(
        #"^gain control of target ([a-z0-9 ]+?)( until end of turn)?\. untap (?:that creature|it|that permanent|that artifact)\. (?:it gains (haste|trample and haste|haste and menace) until end of turn|it gets \+(\d+)/\+0 and gains haste until end of turn|until end of turn, it gets \+(\d+)/\+0 and gains haste)\.( sacrifice it at the beginning of the next end step\.)?$"#
    )
    static let fog = Rx(#"^prevent all combat damage that would be dealt this turn\.?$"#)
    static let tapHost = Rx(#"^tap enchanted creature\.$"#)
    /// Výbava, která se při příchodu sama připojí (Embercleave, Bladed Battle-Fan …).
    static let attachSelf = Rx(#"^attach it to target (creature|legendary creature|[a-z]+) you control\.(?: that creature gains ([a-z, ]+?) until end of turn\.)?$"#)
    static let copySelf = Rx(#"^create a token that's a copy of ~\.$"#)
    /// Aang, Elvish Rejuvenator, Mayael …: z vršku knihovny jedna karta daného druhu na bojiště, zbytek dospod.
    static let digOnto = Rx(
        #"^look at the top (two|three|four|five|six|seven|eight|nine|ten) cards of your library\. (?:you may )?put an? (land|creature|permanent|artifact) card(?: with mana value (\d+) or less| with power (\d+) or greater)? from among them onto the battlefield( tapped)?\. put the rest on the bottom(?: of your library)? in (?:a random|any) order\.$"#
    )
    /// Into the Wilds, Raiders' Karve: „look at the top card of your library. if it's a land card, (?:you may )?put it onto the battlefield (tapped).“
    static let topLand = Rx(#"^look at the top card of your library\. if it's a land card, (?:you may )?put it onto the battlefield( tapped)?\.$"#)
    /// Jen informace nebo přerovnání vršku (engine pořadí vršku nesleduje): věta nemá na simulaci vliv.
    static let lookOnly = Rx(
        #"^look at the top (?:card|(?:two|three|four|five|x) cards) of (?:your|target player's|target opponent's) library(?:, then put them back in any order)?(?:, where x is [a-z ]+, then put them back in any order)?\.$"#
    )
    /// „(You may) gain N life.“ (po odříznutí „you may“ zbude „gain N life.“).
    static let gainBare = Rx(#"^(?:you )?gain (\d+) life\.$"#)
    static let eachLoses = Rx(#"^each player loses (\d+) life\.$"#)
    static let tapOrUntap = Rx(#"^tap or untap target (?:creature|permanent|nonland permanent)\.$"#)
    /// Mana jako efekt spouštěče nebo kouzla: „add {r}{r}.“, „add one mana of any color.“
    static let addMana = Rx(#"^add ((?:\{[wubrgc]\})+|one mana of any color)\.$"#)
    /// „Until your next turn“ (CR 611.2b): -N/-M nebo „can't attack or block“ na jedné soupeřově bytosti, -N/-M všem soupeřovým.
    static let holdOne = Rx(
        #"^(until your next turn, )?(?:up to one )?target creature(?: an opponent controls)? (?:gets -(\d+)/-(\d+)|can't attack or block)( until your next turn)?\.$"#
    )
    static let holdAll = Rx(#"^creatures (?:your opponents control|you don't control) get -(\d+)/-(\d+) until your next turn\.$"#)
    static let untapSelf = Rx(#"^untap ~\.$"#)
    static let untapTarget = Rx(
        #"^untap (another )?target (land|creature|artifact|permanent|artifact or creature|creature or land)(?: you control)?\.$"#
    )
    /// Péče o hřbitov: „exile (up to one) target card from a graveyard“, „exile up to two target cards from a single graveyard“.
    static let graveExile = Rx(#"^exile (?:up to )?(?:(one|two|three|four) )?target cards? from (a|a single) graveyard\.$"#)
    static let graveBottom = Rx(#"^put target card from a graveyard on the bottom of its owner's library\.$"#)
    /// Klíčové akce (CR 701): explore, connive, bolster, support; „karoo“ země vracejí zemi do ruky.
    static let explore = Rx(#"^(it|~) explores(, then it explores again)?\.$"#)
    static let connive = Rx(#"^(it|he|she|~) connives\.$"#)
    static let bolster = Rx(#"^bolster (\d+)\.$"#)
    static let support = Rx(#"^support (\d+)\.$"#)
    static let returnLand = Rx(#"^return a land you control to its owner's hand\.$"#)
    static let leadingUntil = Rx(#"^until end of turn, (?:up to one )?target creature gets \+(\d+)/\+(\d+)(?: and gains ([a-z, ]+?))?\.?$"#)
}

/// Efekty vět z tématu „do konce tahu“; `nil` = věta sem nepatří (čte ji zbytek gramatiky).
func themeEffects(_ text: String) -> [Effect]? {
    // Spouštěč: efekty jsou za první čárkou, hlava zůstává pro `store(trigger:)`.
    let body: String
    if text.hasPrefix("when") || text.hasPrefix("at "), let comma = text.range(of: ", ") {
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
    if let match = ThemePatterns.threaten.first(body), let filter = threatenFilter(match[1]) {
        // Bez „until end of turn“ jen se „sacrifice it at the beginning of the next end step“ (Slave of Bolas).
        guard !match[2].isEmpty || !match[6].isEmpty else { return nil }
        var keywords = Abilities.parse(match[3])
        keywords.insert(.haste)
        let bonus = Int(match[4]) ?? Int(match[5]) ?? 0
        return [.threaten(filter, power: bonus, keywords: keywords, sacrifice: !match[6].isEmpty)]
    }
    if ThemePatterns.tapHost.matches(body) {
        return [.tapHost]
    }
    if let match = ThemePatterns.attachSelf.first(body) {
        let keywords = Abilities.parse(match[2])
        if !match[2].isEmpty && keywords.isEmpty { return nil }
        let kind = match[1]
        let subtype = kind == "creature" || kind == "legendary creature" ? nil : (kind.hasSuffix("s") ? String(kind.dropLast()) : kind)
        return [.attachSelf(subtype: subtype, legendary: kind == "legendary creature", keywords: keywords)]
    }
    if ThemePatterns.copySelf.matches(body) {
        return [.copySelf]
    }
    if let match = ThemePatterns.digOnto.first(body) {
        let types: CardTypes = match[2] == "land" ? .land : match[2] == "creature" ? .creature : match[2] == "artifact" ? .artifact : .permanents
        return [.digOnto(DigOnto(count: themeNumbers[match[1]] ?? 1, types: types, maxValue: Int(match[3]), minPower: Int(match[4]), tapped: !match[5].isEmpty))]
    }
    if let match = ThemePatterns.topLand.first(body) {
        return [.digOnto(DigOnto(count: 1, types: .land, maxValue: nil, minPower: nil, tapped: !match[1].isEmpty))]
    }
    if let match = ThemePatterns.gainBare.first(body) {
        return [.gainLife(.fixed(Int(match[1]) ?? 0))]
    }
    if let match = ThemePatterns.eachLoses.first(body) {
        let amount = Int(match[1]) ?? 0
        return [.loseLifeOpponents(.fixed(amount)), .loseLifeSelf(amount)]
    }
    if ThemePatterns.tapOrUntap.matches(body) {
        // Volba „tap or untap“: pilot klepne nejsilnějšího soupeřova blokaře.
        return [.tapDown(1, stun: false)]
    }
    if let match = ThemePatterns.addMana.first(body) {
        if match[1] == "one mana of any color" { return [.addMana(.fixed(1))] }
        return [.addColoredMana(manaSymbols(match[1]).map { ManaBit.mask([$0]) })]
    }
    if let match = ThemePatterns.holdOne.first(body), match[1].isEmpty != match[4].isEmpty {
        // „Until your next turn“ právě jednou: na začátku, nebo na konci věty.
        if match[2].isEmpty { return [.holdUntilNextTurn(Hold(power: 0, toughness: 0, pacify: true, all: false))] }
        return [.holdUntilNextTurn(Hold(power: Int(match[2]) ?? 0, toughness: Int(match[3]) ?? 0, pacify: false, all: false))]
    }
    if let match = ThemePatterns.holdAll.first(body) {
        return [.holdUntilNextTurn(Hold(power: Int(match[1]) ?? 0, toughness: Int(match[2]) ?? 0, pacify: false, all: true))]
    }
    if ThemePatterns.untapSelf.matches(body) {
        return [.untapSelf]
    }
    if let match = ThemePatterns.untapTarget.first(body) {
        let types: CardTypes = switch match[2] {
        case "land": .land
        case "creature": .creature
        case "artifact": .artifact
        case "artifact or creature": [.artifact, .creature]
        case "creature or land": [.creature, .land]
        default: .permanents
        }
        return [.untapTarget(types, another: !match[1].isEmpty)]
    }
    if let match = ThemePatterns.graveExile.first(body) {
        let count = match[1].isEmpty || match[1] == "one" ? 1 : themeNumbers[match[1]] ?? 1
        // Víc karet jen z jednoho hřbitova (CR 115.3: „from a single graveyard“).
        if count > 1 && match[2] != "a single" { return nil }
        return [.graveyardHate(count, bottom: false)]
    }
    if ThemePatterns.graveBottom.matches(body) {
        return [.graveyardHate(1, bottom: true)]
    }
    // „It“ ve spouštěči znamená kartu samu jen u hlavy „when(ever) ~ …“.
    let selfSubject = { (word: String) in word == "~" || text.hasPrefix("when ~ ") || text.hasPrefix("whenever ~ ") }
    if let match = ThemePatterns.explore.first(body), selfSubject(match[1]) {
        return [.explore(match[2].isEmpty ? 1 : 2)]
    }
    if let match = ThemePatterns.connive.first(body), selfSubject(match[1]) {
        return [.connive]
    }
    if let match = ThemePatterns.bolster.first(body) {
        return [.bolster(Int(match[1]) ?? 1)]
    }
    if let match = ThemePatterns.support.first(body) {
        return [.support(Int(match[1]) ?? 1)]
    }
    if ThemePatterns.returnLand.matches(body) {
        return [.returnLand]
    }
    if ThemePatterns.fog.matches(body) {
        return [.fog]
    }
    if let match = ThemePatterns.leadingUntil.first(body) {
        let keywords = Abilities.parse(match[3])
        if !match[3].isEmpty && keywords.isEmpty { return nil }
        return [.pump(power: .fixed(Int(match[1]) ?? 0), toughness: .fixed(Int(match[2]) ?? 0), keywords: keywords)]
    }
    return nil
}

private let themeNumbers = ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]

/// Věta jen o pohledu na vršek knihovny (bez efektu v simulaci); spouštěč nebo cena se odřízne.
func themeHarmless(_ text: String) -> Bool {
    var body = text
    if let match = text.range(of: #"^[^:"]{1,90}: "#, options: .regularExpression) { body = String(text[match.upperBound...]) }
    if body.hasPrefix("when") || body.hasPrefix("at "), let comma = body.range(of: ", ") { body = String(body[comma.upperBound...]) }
    return ThemePatterns.lookOnly.matches(body)
}

/// „Look at the top N cards … put a [druh] card from among them onto the battlefield“.
/// „Until your next turn“: soupeřova bytost (nebo všechny) dostane -power/-toughness, případně nesmí útočit ani blokovat.
struct Hold: Hashable, Sendable {
    var power: Int
    var toughness: Int
    var pacify: Bool
    var all: Bool
}

/// Účinek „until your next turn“ na permanentu: kdo ho způsobil (končí na začátku jeho tahu) a jaký je.
struct HeldEffect: Hashable, Sendable {
    var seat: Int
    var hold: Hold
}

struct DigOnto: Hashable, Sendable {
    var count: Int
    var types: CardTypes
    var maxValue: Int?
    var minPower: Int?
    var tapped: Bool
}

/// Co jde „ukrást do konce tahu“: jen tvary, které engine umí přesně.
private func threatenFilter(_ phrase: String) -> PermFilter? {
    var words = phrase
    var filter: PermFilter
    for suffix in [" an opponent controls", " you don't control"] where words.contains(suffix) {
        words = words.replacingOccurrences(of: suffix, with: "")
    }
    if let range = words.range(of: #" with (power|mana value) (\d+) or less$"#, options: .regularExpression) {
        let parts = words[range].split(separator: " ")
        let value = Int(parts[parts.count - 3]) ?? 0
        words = String(words[..<range.lowerBound])
        guard words == "creature" else { return nil }
        filter = .creature
        if parts[1] == "power" { filter.maxPower = value } else { filter.maxValue = value }
        return filter
    }
    switch words {
    case "creature", "creature or vehicle": return .creature
    case "artifact or creature": return PermFilter(types: [.artifact, .creature])
    case "artifact": return PermFilter(types: .artifact)
    case "permanent": return PermFilter(types: .permanents)
    default: return nil
    }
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

    /// Konec tahu: oživené permanenty se vrátí do původní podoby, „can't block“ a fog vyprší,
    /// ukradené permanenty se vrátí (nebo obětují, Slave of Bolas).
    func endThemeEffects() {
        fogged = false
        let sacrificed = battlefield.filter { $0.borrowedFrom != nil && $0.sacrificeAtEnd }.map(\.id)
        for id in sacrificed { remove(id, to: .graveyard) }
        for index in battlefield.indices {
            battlefield[index].cantBlock = false
            if let owner = battlefield[index].borrowedFrom {
                if players[owner].alive { battlefield[index].controller = owner }
                battlefield[index].borrowedFrom = nil
                battlefield[index].attacking = nil
            }
            guard let animation = battlefield[index].animation else { continue }
            battlefield[index].types = animation.types
            battlefield[index].basePower = animation.basePower
            battlefield[index].baseToughness = animation.baseToughness
            battlefield[index].baseKeywords = animation.baseKeywords
            battlefield[index].animation = nil
        }
    }

    /// „Until your next turn“: cíl je bytost, kterou účinek zabije, jinak nejsilnější soupeřova bytost.
    func applyHold(_ hold: Hold, controller seat: Int) {
        var targets: [Int] = []
        if hold.all {
            targets = battlefield.filter { $0.controller != seat && $0.isCreature }.map(\.id)
        } else if hold.toughness > 0, let id = bestKill(seat, filter: .creature, damage: hold.toughness, toughnessOnly: true) {
            targets = [id]
        } else {
            let candidates = battlefield.filter {
                $0.controller != seat && $0.isCreature && targetable($0, by: seat) && !(hold.pacify && $0.pacified)
            }
            if let best = candidates.max(by: { threat($0) < threat($1) }) { targets = [best.id] }
        }
        for id in targets {
            guard let index = index(of: id) else { continue }
            battlefield[index].untilNextTurn.append(HeldEffect(seat: seat, hold: hold))
        }
        refreshStatics()
    }

    /// „Untap target …“: moje klepnutá bytost s největší hrozbou, jinak klepnutý permanent daného druhu.
    func untapTarget(_ types: CardTypes, another: Bool, controller seat: Int, source: Int?) {
        let tapped = battlefield.filter {
            $0.controller == seat && $0.tapped && !$0.types.isDisjoint(with: types) && !(another && $0.id == source)
        }
        let best = tapped.filter(\.isCreature).max { threat($0) < threat($1) } ?? tapped.first { $0.types.contains(.land) } ?? tapped.first
        if let best, let index = index(of: best.id) { battlefield[index].tapped = false }
    }

    /// Hřbitov soupeře s nejvíc kartami: pryč jdou nejdražší bytosti, pak nejdražší ostatní karty.
    func graveyardHate(_ count: Int, bottom: Bool, controller seat: Int) {
        guard let victim = opponents(of: seat).filter({ !players[$0].graveyard.isEmpty })
            .max(by: { players[$0].graveyard.count < players[$1].graveyard.count })
        else { return }
        for _ in 0..<count {
            let graveyard = players[victim].graveyard
            guard let pick = graveyard.indices.max(by: { rank(graveyard[$0]) < rank(graveyard[$1]) }) else { return }
            let card = players[victim].graveyard.remove(at: pick)
            if bottom { players[victim].library.insert(card, at: 0) }
        }
        func rank(_ card: Int) -> Int { (cards[card].isCreature ? 100 : 0) + cards[card].manaValue }
    }

    /// Explore (CR 701.44): země z vršku do ruky, jinak +1/+1 žeton; karta zůstane navrchu, pokud ji jde brzy zahrát.
    func explore(_ seat: Int, times: Int, source: Int?) {
        for _ in 0..<times {
            guard let top = players[seat].library.last else { return }
            if cards[top].isLand {
                players[seat].hand.append(players[seat].library.removeLast())
                continue
            }
            if let source, let index = index(of: source), battlefield[index].isCreature { addCounters(index, 1) }
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            if cards[top].manaValue > lands + 2 { players[seat].graveyard.append(players[seat].library.removeLast()) }
        }
    }

    /// Connive (CR 701.50): lízni a odhoď; za odhozenou nezemi +1/+1 žeton.
    func connive(_ seat: Int, source: Int?) {
        draw(seat, 1)
        let before = players[seat].graveyard.count
        discard(seat, 1)
        guard players[seat].graveyard.count > before, let card = players[seat].graveyard.last, !cards[card].isLand,
              let source, let index = index(of: source), battlefield[index].isCreature
        else { return }
        addCounters(index, 1)
    }

    /// Bolster (CR 701.39): N žetonů na moji bytost s nejmenší odolností (při shodě ta nejsilnější).
    func bolster(_ seat: Int, count: Int) {
        let creatures = battlefield.filter { $0.controller == seat && $0.isCreature }
        guard let low = creatures.map(\.toughness).min(),
              let pick = creatures.filter({ $0.toughness == low }).max(by: { threat($0) < threat($1) }),
              let index = index(of: pick.id)
        else { return }
        addCounters(index, count)
    }

    /// Support N (CR 701.41): po žetonu na až N jiných bytostí (u bytosti „other“), nejsilnější napřed.
    func support(_ seat: Int, count: Int, source: Int?) {
        let others = battlefield.filter { $0.controller == seat && $0.isCreature && $0.id != source }
            .sorted { threat($0) > threat($1) }.prefix(count).map(\.id)
        for id in others { if let index = index(of: id) { addCounters(index, 1) } }
    }

    /// „Return a land you control to its owner's hand“ (karoo): klepnutá jiná země, jinak jakákoli jiná, jinak sama.
    func returnLand(_ seat: Int, source: Int?) {
        let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }
        let others = lands.filter { $0.id != source }
        let pick = others.first { $0.tapped && cards[$0.card].basic } ?? others.first { $0.tapped } ?? others.first ?? lands.first
        if let pick { remove(pick.id, to: .hand) }
    }

    /// „Target creature can't block this turn“: nejsilnější soupeřův bytost, která by mohla blokovat.
    func applyCantBlock(_ seat: Int) {
        let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped && !$0.cantBlock }
        guard let best = blockers.max(by: { threat($0) < threat($1) }), let index = index(of: best.id) else { return }
        battlefield[index].cantBlock = true
    }

    /// Act of Treason: nejlepší cizí permanent do konce tahu pod kontrolu, odklepnutý, s hastem (a bonusem).
    func threaten(_ seat: Int, filter: PermFilter, power: Int, keywords: Abilities, sacrifice: Bool) {
        guard let id = bestTarget(seat, filter: filter, destroy: false), let index = index(of: id) else { return }
        note(seat, "bere do konce tahu \(cards[battlefield[index].card].name)")
        if battlefield[index].borrowedFrom == nil { battlefield[index].borrowedFrom = battlefield[index].controller }
        battlefield[index].controller = seat
        battlefield[index].tapped = false
        battlefield[index].attacking = nil
        battlefield[index].attachedTo = nil
        battlefield[index].tempPower += power
        battlefield[index].tempKeywords.formUnion(keywords)
        battlefield[index].sacrificeAtEnd = sacrifice
        refreshStatics()
    }

    /// Fog v ruce obránce: zahraje ho po blokování, když by jinak dostal smrtelné nebo velké zranění.
    func castFogs(attacker seat: Int) {
        for defender in players.indices where defender != seat && players[defender].alive && !fogged {
            let incoming = battlefield.filter { $0.attacking == defender && !$0.blocked }.map(\.power).reduce(0, +)
            guard incoming > 0, incoming >= players[defender].life || incoming >= max(6, players[defender].life / 3) else { continue }
            guard let handIndex = players[defender].hand.firstIndex(where: { card in
                let model = cards[card]
                return model.instantSpeed && model.modes.contains([.fog]) && canPay(defender, spellCost(defender, card, fromHand: true))
            }) else { continue }
            let card = players[defender].hand[handIndex]
            guard putOnStack(defender, card: card, handIndex: handIndex, commanderSlot: nil, x: 0, mode: cards[card].modes.firstIndex(of: [.fog]) ?? 0) else { continue }
            note(defender, "hraje \(cards[card].name) proti útoku za \(incoming)")
            resolveStack()
        }
    }

    /// „Tap enchanted creature“: klepne bytost, ke které je zdroj připojený.
    func tapHost(_ source: Int?) {
        guard let source, let aura = battlefield.first(where: { $0.id == source }), let host = aura.attachedTo,
              let index = index(of: host) else { return }
        battlefield[index].tapped = true
    }

    /// „When ~ enters, attach it to target creature you control“: připojí se k nejlepší vlastní bytosti.
    func attachSelf(_ source: Int?, seat: Int, subtype: String?, legendary: Bool, keywords: Abilities) {
        guard let source, let equipment = index(of: source) else { return }
        let hosts = battlefield.filter { permanent in
            guard permanent.controller == seat, permanent.isCreature, permanent.id != source else { return false }
            if let subtype, !cards[permanent.card].isType(subtype) { return false }
            return !legendary || cards[permanent.card].legendary
        }
        guard let host = hosts.max(by: { threat($0) < threat($1) }), let hostIndex = index(of: host.id) else { return }
        battlefield[equipment].attachedTo = host.id
        battlefield[hostIndex].tempKeywords.formUnion(keywords)
        refreshStatics()
    }

    /// „Create a token that's a copy of ~“: žeton je kopie karty, které schopnost patří.
    func copySelf(_ source: Int?, seat: Int) {
        guard let source, let permanent = battlefield.first(where: { $0.id == source }) else { return }
        let model = cards[permanent.printed ?? permanent.card]
        for _ in 0..<min(6, tokenCount(1, controller: seat)) { enter(permanent.card, controller: seat, token: true) }
        note(seat, "kopíruje \(model.name)")
    }

    /// Z vršku knihovny vybere nejlepší vhodnou kartu na bojiště, zbytek jde dospod.
    func digOnto(_ seat: Int, _ dig: DigOnto) {
        let library = players[seat].library
        let seen = Array(library.suffix(dig.count))
        guard !seen.isEmpty else { return }
        players[seat].library.removeLast(seen.count)
        let fits = seen.filter { card in
            let model = cards[card]
            guard !model.types.isDisjoint(with: dig.types) else { return false }
            if let maximum = dig.maxValue, model.manaValue > maximum { return false }
            if let minimum = dig.minPower, !model.isCreature || model.power < minimum { return false }
            return true
        }
        let pick = fits.max { cards[$0].manaValue + (cards[$0].isLand ? 0 : 1) < cards[$1].manaValue + (cards[$1].isLand ? 0 : 1) }
        var rest = seen
        if let pick, let position = rest.firstIndex(of: pick) { rest.remove(at: position) }
        players[seat].library.insert(contentsOf: rest.shuffled(using: &random), at: 0)
        guard let pick else { return }
        let id = enter(pick, controller: seat)
        if dig.tapped, let index = index(of: id) { battlefield[index].tapped = true }
        note(seat, "z vršku knihovny dává na bojiště \(cards[pick].name)")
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
