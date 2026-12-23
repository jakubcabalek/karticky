import Foundation

// Poznámky, které závisí na obou kartách naráz, a načasování na zásobníku.

func pairNotes(_ first: InteractionCard, _ second: InteractionCard) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    for (one, other) in [(first, second), (second, first)] {
        if one.has("lifelink"), other.says("(players|your opponents|each opponent) can't gain life") {
            notes.append(InteractionNote(
                kind: .outcome, title: "Lifelink nic nepřidá",
                text: "\(one.name) má lifelink, ale \(other.name) zakazuje získávat životy. Poškození se způsobí normálně, životy nepřibudou.",
                rule: "702.15", topics: ["lifelink", "gain life"]
            ))
        }
        if one.diesTrigger || one.usesGraveyard,
           other.says("would (be put into|die)[^.]*graveyard[^.]*exile it instead|would die, exile it instead") {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(one.name) do hřbitova nedojde",
                text: "\(other.name) posílá karty, které by šly do hřbitova, do exilu. \(one.name) proto „neumře“: "
                    + "nespustí se „when ~ dies“ a nedá se použít ani ze hřbitova.",
                rule: "614", topics: ["exile it instead", "dies", "graveyard"]
            ))
        }
        if one.usesGraveyard, other.says("exile [^.]*graveyard") {
            notes.append(InteractionNote(
                kind: .timing, title: "Hřbitov: kdo dřív",
                text: "\(other.name) umí vyhostit kartu nebo celý hřbitov. Když ji použije v reakci, dřív než \(one.name) ze hřbitova "
                    + "vytáhneš, nebude co použít. Když už je schopnost \(one.name) na zásobníku, vyhoštění ji nezruší, jen může zmizet cíl.",
                rule: "117", topics: ["graveyard", "exile"]
            ))
        }
        if one.entersTrigger, other.says("(creatures|permanents)[^.]*entering[^.]*don't cause abilities to trigger") {
            notes.append(InteractionNote(
                kind: .outcome, title: "„When ~ enters“ se nespustí",
                text: "\(other.name) zakazuje spouštět schopnosti příchodem na bojiště, takže schopnost \(one.name) při příchodu neproběhne.",
                rule: "603", topics: ["enters", "trigger"]
            ))
        }
        if one.has("protection") || one.says("prevent"), other.says("damage can't be prevented") {
            notes.append(InteractionNote(
                kind: .outcome, title: "Poškození nejde zabránit",
                text: "\(other.name) říká, že poškození nejde zabránit. Ochrana (protection) ani jiné zabránění u \(one.name) tedy poškození nezastaví.",
                rule: "614", topics: ["prevent", "can't be prevented"]
            ))
        }
        if other.says("(enters|enter) (the battlefield )?as a copy of|create a token that's a copy of|becomes a copy of"), one.isPermanent {
            notes.append(InteractionNote(
                kind: .rule, title: "\(other.name) může kopírovat \(one.name)",
                text: "Kopie převezme jen to, co je vytištěné (jméno, cenu, typy, text, sílu/odolnost), ne žetony, aury, "
                    + "vybavení ani efekty, které na \(one.name) zrovna působí.",
                rule: "707", topics: ["copy"]
            ))
        }
    }
    for (one, other) in [(first, second), (second, first)] {
        if one.cantLose || one.opponentsCantWin, other.winsOrMakesLose {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(one.name): tahle výhra neprojde",
                text: one.cantLose
                    ? "Dokud je \(one.name) na bojišti, její hráč nemůže prohrát a soupeři nemůžou vyhrát, takže efekt „win/lose the game“ "
                        + "od \(other.name) nic neudělá. Nejdřív je potřeba \(one.name) odstranit."
                    : "\(one.name) zakazuje soupeřům vyhrát hru, takže „you win the game“ od \(other.name) nic neudělá.",
                rule: "104", topics: ["lose the game", "win the game"]
            ))
        }
        if one.silencesOpponentsOnOwnTurn, other.isInstantSpeed {
            notes.append(InteractionNote(
                kind: .timing, title: "V tahu \(one.name) se neodpovídá",
                text: "Během tahu hráče, který ovládá \(one.name), nemůže druhý hráč sesílat kouzla, takže \(other.name) "
                    + "zahraje jen ve svém tahu (a v tahu ostatních hráčů).",
                rule: "101", topics: ["can't cast spells during your turn"]
            ))
        }
        if one.stopsSearch, other.searchesLibrary {
            notes.append(InteractionNote(
                kind: .outcome, title: "\(other.name) nemůže prohledat knihovnu",
                text: "\(one.name) zakazuje prohledávat knihovny. Část efektu \(other.name), která hledá v knihovně, neproběhne; zbytek ano.",
                rule: "101", topics: ["search", "library"]
            ))
        }
    }
    if first.hasReplacement, second.hasReplacement {
        notes.append(InteractionNote(
            kind: .rule, title: "Dva náhradní efekty",
            text: "Obě karty mají náhradní efekt („instead“, „enters with“ …). Když se oba týkají stejné události, "
                + "pořadí volí hráč, kterého se událost týká (nebo ovladatel ovlivněného objektu); každý se použije jen jednou.",
            rule: "614", topics: ["replacement effect", "instead"]
        ))
    }
    if first.changesOthers, second.changesOthers {
        notes.append(InteractionNote(
            kind: .rule, title: "Stálé efekty se skládají po vrstvách",
            text: "Obě karty trvale mění jiné objekty. Efekty se použijí po vrstvách (kopie, ovládání, text, typ, barva, schopnosti, síla/odolnost) "
                + "a uvnitř vrstvy podle časového razítka: co přišlo na bojiště později, použije se později.",
            rule: "613", topics: ["layer", "timestamp", "dependency"]
        ))
    }
    if first.hasTriggers, second.hasTriggers {
        notes.append(InteractionNote(
            kind: .rule, title: "Obě schopnosti se spustí naráz",
            text: "Když se schopnosti obou karet spustí současně, napřed dá své na zásobník hráč na tahu, pak ten druhý (APNAP). "
                + "Vyhodnotí se proto nejdřív schopnost hráče, který na tahu není. Své vlastní schopnosti si každý seřadí, jak chce.",
            rule: "603", topics: ["trigger", "apnap", "same time"]
        ))
    }
    return notes
}

func timingNotes(_ mine: InteractionCard, _ theirs: InteractionCard) -> [InteractionNote] {
    var notes: [InteractionNote] = []
    for card in [mine, theirs] {
        notes.append(InteractionNote(kind: .timing, title: "Kdy jde zahrát \(card.name)", text: speedText(card),
                                     rule: card.isLand ? "305" : (card.isInstantSpeed ? "117" : "307"),
                                     topics: []))
        if card.has("split second") {
            notes.append(InteractionNote(
                kind: .timing, title: "\(card.name) má split second",
                text: "Dokud je \(card.name) na zásobníku, nikdo na ni neodpoví kouzlem ani aktivovanou schopností (jen manovými). "
                    + "Spouštěné schopnosti se spouštět dál můžou.",
                rule: "702.61", topics: ["split second"]
            ))
        }
    }
    let canRespond = [mine, theirs].filter { $0.isInstantSpeed || !$0.activatedAbilities.isEmpty }
    if !canRespond.isEmpty {
        let names = canRespond.map(\.name).joined(separator: " i ")
        notes.append(InteractionNote(
            kind: .timing, title: "Kdo odpoví později, vyhodnotí se dřív",
            text: "\(names) \(canRespond.count > 1 ? "jdou" : "jde") použít i v reakci, když je něco na zásobníku. "
                + "Zásobník se vyhodnocuje odshora: co se zahraje nebo aktivuje později, proběhne dřív. "
                + "Typicky: soupeř zahraje odstranění, ty v reakci aktivuješ schopnost (třeba obětování nebo ochranu) a ta proběhne první.",
            rule: "117", topics: ["stack", "respond", "in response"]
        ))
    }
    return notes
}

private func speedText(_ card: InteractionCard) -> String {
    if card.isLand {
        return "\(card.name) je země: zahraješ ji jednou za tah ve své hlavní fázi s prázdným zásobníkem. Nejde na zásobník, nedá se na ni odpovědět."
    }
    var text: String
    if card.types.contains("instant") {
        text = "\(card.name) je instant: jde zahrát kdykoli máš prioritu, i v tahu soupeře a v reakci na jeho kouzlo."
    } else if card.has("flash") {
        text = "\(card.name) má flash: jde zahrát kdykoli, jako instant, i v tahu soupeře."
    } else {
        text = "\(card.name) jde zahrát jen ve vlastním tahu v hlavní fázi s prázdným zásobníkem, takže jí na nic neodpovíš."
    }
    let abilities = card.activatedAbilities
    if !abilities.isEmpty {
        let sorcery = abilities.allSatisfy { $0.contains("activate only as a sorcery") || $0.hasPrefix("+") || $0.hasPrefix("−") || $0.hasPrefix("-") }
        text += sorcery
            ? " Její aktivované schopnosti jen ve tvém tahu, jako sorcery."
            : " Na bojišti má aktivovanou schopnost, kterou jde použít i v reakci (jako instant)."
    }
    return text
}
