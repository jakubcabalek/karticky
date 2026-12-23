import Foundation

// Česká vysvětlení, co efekt jedné karty udělá s druhou (zničení, exil, poškození, protikouzlo …).

/// Poznámky k tomu, co efekty karty `source` udělají s kartou `target` druhého hráče.
func effectNotes(from source: InteractionCard, on target: InteractionCard) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    for effect in cardEffects(source) {
        // Protikouzla míří na kouzlo na zásobníku; hexproof, shroud a ward chrání jen permanenty na bojišti (702.11, 702.18, 702.21).
        let hit: Applies
        switch effect.kind {
        case .counterSpell:
            hit = target.isLand ? .no : applies(effect.descriptor, to: target)
        case .counterAbility:
            hit = target.hasTriggers || !target.activatedAbilities.isEmpty ? .yes : .no
        default:
            hit = target.isPermanent ? applies(effect.descriptor, to: target) : .no
        }
        if hit == .no { continue }
        var condition = ""
        if case .maybe(let reason) = hit { condition = " (jen \(reason))" }
        // Zákazy na kartě samotné mají přednost před obecnými pravidly (101.2: „can't“ vyhrává nad „can“).
        if let guarded = staticGuardNote(effect, source, target) {
            notes.append(guarded)
            continue
        }
        if effect.targeted, effect.kind != .counterSpell, effect.kind != .counterAbility,
           let blocked = targetingNote(source, target, condition: condition) {
            notes.append(blocked)
            if blocked.kind == .outcome, blocked.topics.contains("can't be the target") { continue }
        } else if !effect.targeted, effect.kind != .counterSpell, effect.kind != .counterAbility, target.has("hexproof") || target.has("shroud") || target.has("ward") {
            notes.append(InteractionNote(
                kind: .outcome, title: "Necílí, takže ochrana nepomůže",
                text: "\(source.name) nic necílí (zasáhne všechno, co odpovídá popisu, nebo si vybírá hráč), "
                    + "proto \(target.name) nechrání hexproof, shroud ani ward.",
                rule: "115", topics: ["target", "hexproof", "shroud", "ward"]
            ))
        }
        notes += kindNotes(effect, source, target, condition: condition)
    }
    return notes
}

/// Zákaz na zasažené kartě, který efekt úplně zastaví, nebo `nil`.
private func staticGuardNote(_ effect: CardEffect, _ source: InteractionCard, _ target: InteractionCard) -> InteractionNote? {
    switch effect.kind {
    case .edict where target.refusesOpponentSacrifice:
        return InteractionNote(
            kind: .outcome, title: "\(target.name): soupeř tě nedonutí obětovat",
            text: "\(target.labelCapitalized) říká, že kouzla a schopnosti soupeřů tě nemůžou donutit obětovat permanenty. "
                + "Obětování od \(source.name) proto vůbec neproběhne, nic neobětuješ (ani jiného tvora). "
                + "Zákaz („can't“) má přednost před tím, co efekt dovoluje nebo nařizuje. Ostatní části \(source.name) fungují dál.",
            rule: "101", topics: ["sacrifice", "can't cause you to sacrifice"]
        )
    case .damage where target.preventsDamageToSelf && !source.says("damage can't be prevented"),
         .fight where target.preventsDamageToSelf && !source.says("damage can't be prevented"):
        return InteractionNote(
            kind: .outcome, title: "Poškození \(target.name) se zabrání",
            text: "\(target.labelCapitalized) má zabránění veškerého poškození, které by jí bylo způsobeno, takže jí \(source.name) neublíží.",
            rule: "614", topics: ["prevent", "damage"]
        )
    default:
        return nil
    }
}

/// Cílení: shroud, hexproof, ochrana (protection) a ward. `nil`, když cílit jde bez potíží.
private func targetingNote(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> InteractionNote? {
    let title = "\(source.name) nemůže zacílit \(target.name)"
    let topics = ["target", "can't be the target"]
    if target.has("shroud") {
        return InteractionNote(kind: .outcome, title: title,
                               text: "\(target.labelCapitalized) má shroud: nikdo na ni nemůže cílit, takže \(source.name) ji nezasáhne\(condition).",
                               rule: "702.18", topics: topics + ["shroud"])
    }
    if target.has("hexproof") {
        if let quality = target.hexproofFrom {
            let protected = interactionColorCodes[quality].map { source.colors.contains($0) } ?? source.types.contains(quality)
            if protected {
                return InteractionNote(kind: .outcome, title: title,
                                       text: "\(target.labelCapitalized) má hexproof from \(quality): soupeři na ni nemůžou cílit "
                                           + "takovými kouzly a schopnostmi, takže \(source.name) ji nezasáhne.",
                                       rule: "702.11", topics: topics + ["hexproof"])
            }
        } else {
            return InteractionNote(kind: .outcome, title: title,
                                   text: "\(target.labelCapitalized) má hexproof: soupeř na ni nemůže cílit kouzly ani schopnostmi. "
                                       + "Na plošné efekty, které necílí, hexproof nefunguje.",
                                   rule: "702.11", topics: topics + ["hexproof"])
        }
    }
    if target.isProtected(from: source) {
        return InteractionNote(kind: .outcome, title: title,
                               text: "\(target.labelCapitalized) má ochranu (protection from \(target.protections.joined(separator: ", "))), "
                                   + "která se týká i karty \(source.name): nejde na ni cílit a poškození od ní je zabráněno.",
                               rule: "702.16", topics: topics + ["protection"])
    }
    if let cost = target.wardCost {
        let price = cost.isEmpty ? "cenu za ward" : cost
        return InteractionNote(kind: .outcome, title: "Ward: \(target.name) se brání",
                               text: "Když \(source.name) zacílí \(target.name), spustí se ward. Pokud hráč, který cílil, nezaplatí \(price), "
                                   + "kouzlo nebo schopnost se zruší (counter) a nic neudělá. Ward je spouštěná schopnost, takže se dá zaplatit až po zacílení.",
                               rule: "702.21", topics: ["ward"])
    }
    return nil
}

private func kindNotes(_ effect: CardEffect, _ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    switch effect.kind {
    case .destroy: return destroyNotes(source, target, condition: condition)
    case .exile: return exileNotes(source, target, condition: condition)
    case .damage(let amount): return damageNotes(amount, source, target, condition: condition)
    case .shrink(let amount): return shrinkNotes(amount, permanent: false, source, target, condition: condition)
    case .minusCounters(let amount): return shrinkNotes(amount, permanent: true, source, target, condition: condition)
    case .bounce: return [bounceNote(source, target, condition: condition)]
    case .edict: return edictNotes(source, target, condition: condition)
    case .counterSpell: return counterNotes(source, target, sentence: effect.sentence, condition: condition)
    case .counterAbility: return [counterAbilityNote(source, target)]
    case .steal:
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) ukradne \(target.name)",
            text: "Ovládání \(target.name) přejde na druhého hráče\(condition). Nový majitel s ní v tom tahu nemůže útočit ani používat schopnosti s {T}, "
                + "pokud nemá haste (vyvolávací únava). Aury a žetony na ní zůstanou.",
            rule: "302.6", topics: ["control", "gain control"]
        )]
    case .fight: return fightNotes(source, target, condition: condition)
    case .loseAbilities:
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) ztratí schopnosti",
            text: "\(source.name) vezme \(target.name) všechny schopnosti\(condition), včetně klíčových slov jako indestructible nebo hexproof. "
                + "Co dostane později jiným efektem, zase má (vrstva 6, rozhoduje časové razítko).",
            rule: "613", topics: ["loses all abilities", "layer", "timestamp"]
        )]
    }
}

private func leaveNotes(_ target: InteractionCard, dies: Bool) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    if dies, target.diesTrigger {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name): „když zemře“ se spustí",
            text: "\(target.name) jde do hřbitova, takže se spustí její schopnost „when ~ dies“. Spouští se, i když ji zničil soupeř.",
            rule: "603", topics: ["dies", "leaves the battlefield"]
        ))
    }
    if dies, target.has("undying") {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) se vrátí (undying)",
            text: "Pokud na ní nebyl žeton +1/+1, vrátí se z hřbitova na bojiště s žetonem +1/+1.",
            rule: "702.93", topics: ["undying"]
        ))
    }
    if dies, target.has("persist") {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) se vrátí (persist)",
            text: "Pokud na ní nebyl žeton -1/-1, vrátí se z hřbitova na bojiště s žetonem -1/-1.",
            rule: "702.79", topics: ["persist"]
        ))
    }
    return notes
}

private func destroyNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    if target.has("indestructible") {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) nezničí \(target.name)",
            text: "\(target.labelCapitalized) je indestructible: efekty „destroy“ ji nezničí\(condition), zůstane na bojišti. "
                + "Projde jen vyhoštění, obětování, vrácení do ruky nebo snížení odolnosti na 0.",
            rule: "702.12", topics: ["indestructible", "destroy"]
        )]
    }
    if target.regenerates, !source.says("can't be regenerated") {
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) se může regenerovat",
            text: "\(source.name) by \(target.name) zničila\(condition), ale ta se může v reakci regenerovat: místo zničení se tapne, "
                + "odstraní se z boje a zmizí z ní poškození. Regenerovat je potřeba dřív, než se zničení vyhodnotí.",
            rule: "701.19", topics: ["regenerate", "destroy"]
        )]
    }
    var notes = [InteractionNote(
        kind: .outcome, title: "\(source.name) zničí \(target.name)",
        text: "\(target.labelCapitalized) se zničí a jde do hřbitova\(condition)."
            + (source.says("can't be regenerated") && target.regenerates ? " Regenerovat se nesmí." : ""),
        rule: "701.8", topics: ["destroy"]
    )]
    notes += leaveNotes(target, dies: target.isCreature)
    return notes
}

private func exileNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    let returns = source.says("return (it|that card|the exiled card|those cards)[^.]*to the battlefield")
    var text = "\(target.labelCapitalized) jde do exilu\(condition). Neumře, takže se nespustí „when ~ dies“, undying ani persist, "
        + "a nezachrání ji indestructible ani regenerace."
    if returns {
        text += " Pak se vrátí na bojiště jako nový objekt: bez žetonů, aur a poškození, a znovu se spustí „when ~ enters“."
    }
    var notes = [InteractionNote(
        kind: .outcome, title: returns ? "\(source.name) \(target.name) vyhostí a vrátí" : "\(source.name) vyhostí \(target.name)",
        text: text, rule: "701.13", topics: ["exile", "indestructible"]
    )]
    if returns, target.entersTrigger {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) znovu přijde na bojiště",
            text: "Po návratu z exilu se znovu spustí její „when ~ enters“.",
            rule: "400.7", topics: ["enters", "new object"]
        ))
    }
    return notes
}

private func damageNotes(_ amount: Int?, _ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    if target.isProtected(from: source) {
        return [InteractionNote(
            kind: .outcome, title: "Poškození od \(source.name) se zabrání",
            text: "\(target.labelCapitalized) má ochranu, která se týká karty \(source.name): veškeré poškození od ní je zabráněno, "
                + "i když necílí (např. „each creature“).",
            rule: "702.16", topics: ["protection", "damage", "prevent"]
        )]
    }
    if target.types.contains("planeswalker"), !target.isCreature {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) zraní planeswalkera",
            text: "Poškození planeswalkerovi \(target.name) sebere stejný počet žetonů věrnosti\(condition). Při 0 věrnosti jde do hřbitova.",
            rule: "306", topics: ["loyalty", "damage"]
        )]
    }
    guard target.isCreature else { return [] }
    let deathtouch = source.has("deathtouch")
    let infect = source.has("infect") || source.has("wither")
    guard let toughness = target.toughness else {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) zraní \(target.name)",
            text: "Odolnost \(target.name) se počítá ze hry (*), takže záleží na stavu stolu. Tvor zemře, když poškození dosáhne jeho odolnosti\(condition).",
            rule: "704", topics: ["damage", "lethal damage"]
        )]
    }
    let amountText = amount.map(String.init) ?? "X"
    if infect {
        let dead = amount.map { $0 >= toughness } ?? false
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) dá \(target.name) žetony -1/-1",
            text: "\(source.name) má infect/wither: poškození tvorům dává žetony -1/-1 (\(amountText)). Ty zůstanou natrvalo a "
                + (dead ? "odolnost klesne na 0, takže \(target.name) zemře i jako indestructible." : "zmenší ji."),
            rule: source.has("infect") ? "702.90" : "702.80", topics: ["-1/-1 counter", "infect", "wither"]
        )]
    }
    let lethal = deathtouch || (amount.map { $0 >= toughness } ?? false)
    if target.has("indestructible") {
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) poškození přežije",
            text: "\(source.name) jí způsobí \(amountText) poškození\(condition), ale \(target.name) je indestructible: "
                + "ani smrtelné poškození (ani deathtouch) ji nezničí. Poškození zmizí na konci tahu.",
            rule: "702.12", topics: ["indestructible", "damage", "deathtouch"]
        )]
    }
    if amount == nil, !deathtouch {
        return [InteractionNote(
            kind: .outcome, title: "\(source.name) zabije \(target.name), když X ≥ \(toughness)",
            text: "\(target.labelCapitalized) má odolnost \(toughness). Zemře, když jí X poškození dosáhne\(condition).",
            rule: "704", topics: ["damage", "lethal damage"]
        )]
    }
    if lethal {
        var notes = [InteractionNote(
            kind: .outcome, title: "\(source.name) zabije \(target.name)",
            text: deathtouch
                ? "\(source.name) má deathtouch: stačí jakékoli poškození a \(target.name) zemře\(condition)."
                : "\(amountText) poškození stačí na odolnost \(toughness), \(target.name) zemře\(condition).",
            rule: deathtouch ? "702.2" : "704", topics: ["damage", "lethal damage", "deathtouch"]
        )]
        if target.regenerates {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(target.name) se může regenerovat",
                text: "Smrtelné poškození tvora ničí, takže ho regenerace (zaplacená předem) zachrání.",
                rule: "701.19", topics: ["regenerate"]
            ))
        }
        notes += leaveNotes(target, dies: true)
        return notes
    }
    return [InteractionNote(
        kind: .outcome, title: "\(target.name) přežije",
        text: "\(amountText) poškození nestačí na odolnost \(toughness), \(target.name) přežije\(condition). Poškození zmizí na konci tahu.",
        rule: "704", topics: ["damage"]
    )]
}

private func shrinkNotes(_ amount: Int?, permanent: Bool, _ source: InteractionCard, _ target: InteractionCard,
                         condition: String) -> [InteractionNote] {
    guard target.isCreature else { return [] }
    let rule = "704"
    let topics = permanent ? ["-1/-1 counter", "toughness 0"] : ["toughness 0", "-x/-x"]
    let how = permanent ? "Žetony -1/-1 zůstávají natrvalo" : "Zmenšení platí do konce tahu"
    var notes: [InteractionNote] = []
    if let amount, let toughness = target.toughness {
        if amount >= toughness {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(target.name) zemře na odolnost 0",
                text: "\(source.name) jí sníží odolnost na \(toughness - amount)\(condition). Tvor s odolností 0 nebo méně jde do hřbitova "
                    + "jako stavová akce, takže nepomůže indestructible ani regenerace.",
                rule: rule, topics: topics + ["indestructible"]
            ))
            notes += leaveNotes(target, dies: true)
        } else {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(target.name) se zmenší, ale přežije",
                text: "Odolnost klesne na \(toughness - amount)\(condition). \(how).",
                rule: rule, topics: topics
            ))
        }
    } else {
        notes.append(InteractionNote(
            kind: .outcome, title: "\(target.name) se zmenší",
            text: "Když odolnost klesne na 0 nebo méně, \(target.name) zemře i jako indestructible\(condition). \(how).",
            rule: rule, topics: topics + ["indestructible"]
        ))
    }
    if permanent, target.says("\\+1/\\+1 counter") {
        notes.append(InteractionNote(
            kind: .outcome, title: "Žetony +1/+1 a -1/-1 se ruší",
            text: "Když má permanent žetony +1/+1 i -1/-1 zároveň, po páru se odstraní (stavová akce).",
            rule: "704", topics: ["+1/+1 counter", "-1/-1 counter"]
        ))
    }
    return notes
}

private func bounceNote(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> InteractionNote {
    InteractionNote(
        kind: .outcome, title: "\(source.name) vrátí \(target.name) do ruky",
        text: "\(target.labelCapitalized) se vrátí majiteli do ruky\(condition). Neumře (indestructible nepomůže, „dies“ se nespustí), "
            + "ztratí žetony a aury a při dalším zahrání je to nový objekt. Žeton by přestal existovat.",
        rule: "400.7", topics: ["owner's hand", "return"]
    )
}

private func edictNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    var notes = [InteractionNote(
        kind: .outcome, title: "\(source.name): obětování",
        text: "\(source.name) nutí hráče obětovat permanent; vybírá si sám hráč, který obětuje. Pokud je \(target.name) jediná, která sedí, "
            + "musí ji obětovat\(condition). Necílí ji to, takže nepomůže hexproof, shroud, ward, ochrana ani indestructible.",
        rule: "701.21", topics: ["sacrifice", "indestructible", "hexproof"]
    )]
    notes += leaveNotes(target, dies: target.isCreature)
    return notes
}

private func counterNotes(_ source: InteractionCard, _ target: InteractionCard, sentence: String, condition: String) -> [InteractionNote] {
    if target.has("split second") {
        return [InteractionNote(
            kind: .outcome, title: "Na \(target.name) se nedá odpovědět",
            text: "\(target.labelCapitalized) má split second: dokud je na zásobníku, nikdo nemůže sesílat kouzla ani aktivovat schopnosti "
                + "(kromě manových). \(source.name) ji proto nezruší.",
            rule: "702.61", topics: ["split second", "counter"]
        )]
    }
    if target.cantBeCountered {
        return [InteractionNote(
            kind: .outcome, title: "\(target.name) nejde zrušit",
            text: "\(target.labelCapitalized) „can't be countered“. \(source.name) ji může zacílit, ale nezruší ji; "
                + "ostatní části efektu (třeba lízání) proběhnou.",
            rule: "701.6", topics: ["can't be countered", "counter"]
        )]
    }
    var text = "Když \(target.name) sešle druhý hráč, \(source.name) ji může zrušit\(condition), dokud je na zásobníku: "
        + "nevyhodnotí se a jde do hřbitova."
    if sentence.contains("unless its controller pays") || sentence.contains("unless that player pays") {
        text += " Zruší ji jen tehdy, když hráč nezaplatí požadovanou cenu."
    }
    if target.isPermanent {
        text += " Na bojiště tedy vůbec nepřijde, takže se nespustí ani „when ~ enters“."
    }
    var notes = [InteractionNote(kind: .outcome, title: "\(source.name) zruší \(target.name)", text: text,
                                 rule: "701.6", topics: ["counter", "spell"])]
    if target.castTrigger {
        notes.append(InteractionNote(
            kind: .outcome, title: "„When you cast“ proběhne i tak",
            text: "Schopnost \(target.name) „when you cast“ se spustí už při seslání a jde na zásobník nad kouzlo. "
                + "Vyhodnotí se, i když se samotné kouzlo zruší.",
            rule: "603", topics: ["when you cast", "counter"]
        ))
    }
    return notes
}

private func counterAbilityNote(_ source: InteractionCard, _ target: InteractionCard) -> InteractionNote {
    InteractionNote(
        kind: .outcome, title: "\(source.name) zruší schopnost \(target.name)",
        text: "\(source.name) ruší spouštěné nebo aktivované schopnosti na zásobníku (ne samotnou kartu). Zruší třeba schopnost "
            + "\(target.name), která se právě spustila nebo aktivovala; zaplacená cena se nevrací.",
        rule: "701.6", topics: ["counter", "ability"]
    )
}

private func fightNotes(_ source: InteractionCard, _ target: InteractionCard, condition: String) -> [InteractionNote] {
    guard target.isCreature else { return [] }
    if target.isProtected(from: source) {
        return [InteractionNote(
            kind: .outcome, title: "Souboj od \(source.name) nic neudělá",
            text: "\(target.labelCapitalized) má ochranu, která se týká \(source.name): nejde zacílit a poškození se zabrání.",
            rule: "702.16", topics: ["protection", "fight"]
        )]
    }
    return [InteractionNote(
        kind: .outcome, title: "\(source.name): tvor udeří \(target.name)",
        text: "Tvor, kterého \(source.name) vybere, způsobí \(target.name) poškození rovné své síle\(condition) (u „fight“ vrací úder i \(target.name)). "
            + "Deathtouch a lifelink toho tvora platí i tady. \(target.name) zemře, když poškození dosáhne odolnosti"
            + (target.toughness.map { " \($0)" } ?? "")
            + (target.has("indestructible") ? ", ale je indestructible, takže přežije." : "."),
        rule: "701.14", topics: ["fight", "damage"]
    )]
}
