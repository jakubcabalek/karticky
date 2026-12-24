import Foundation

// Změny podoby karty: lícem dolů, otočení, kopie a mutace.

extension EngineGame {
    /// Permanent lícem dolů (CR 708.2): bezejmenná bezbarvá bytost 2/2 bez schopností, skutečná karta je `printed`.
    @discardableResult
    func enterFaceDown(_ card: Int, controller: Int, upCost: EngineCost?, megamorph: Bool, ward: Bool, tapped: Bool = false) -> Int {
        cards.append(.faceDown(ward: ward))
        let id = enter(cards.count - 1, controller: controller, tapped: tapped)
        if let index = index(of: id) {
            battlefield[index].printed = card
            battlefield[index].faceDown = true
            battlefield[index].upCost = upCost
            battlefield[index].megamorph = megamorph
        }
        return id
    }

    /// Manifest (CR 701.40): vrchní karta lícem dolů; otočit jde za její manovou cenu, je-li to bytost, nebo za morph.
    /// Manifest dread (CR 701.62): ze dvou vrchních se manifestuje lepší bytost, druhá jde do hřbitova. Cloak: ward {2}.
    func manifest(_ seat: Int, dread: Bool, cloak: Bool) {
        var top: [Int] = []
        for _ in 0..<(dread ? 2 : 1) {
            if let card = players[seat].library.popLast() { top.append(card) }
        }
        guard !top.isEmpty else { return }
        let pick = top.indices.max { manifestValue(top[$0]) < manifestValue(top[$1]) } ?? 0
        let card = top.remove(at: pick)
        players[seat].graveyard += top
        let model = cards[card]
        var upCost: EngineCost? = model.isCreature ? model.cost : nil
        var mega = false
        if let morph = model.morph, upCost == nil || morph.total < upCost!.total {
            upCost = morph
            mega = model.megamorph
        }
        note(seat, cloak ? "zahaluje (cloak) vrchní kartu knihovny" : "manifestuje vrchní kartu knihovny")
        enterFaceDown(card, controller: seat, upCost: upCost, megamorph: mega, ward: cloak)
    }

    /// Jak dobrá je karta lícem dolů: bytost, kterou jde otočit, podle těla; ostatní nic.
    private func manifestValue(_ card: Int) -> Int {
        let model = cards[card]
        guard model.isCreature || model.morph != nil else { return 0 }
        return 1 + model.power + model.toughness
    }

    /// Otočí permanent lícem nahoru (CR 708.8: zvláštní akce, nejde přes zásobník; spouštěče „when ~ is turned face up“
    /// ano). Megamorph přidá +1/+1 žeton. `false` = nejde otočit nebo zaplatit.
    @discardableResult
    func turnFaceUp(_ id: Int, pay paying: Bool = true) -> Bool {
        guard let start = index(of: id), battlefield[start].faceDown, let real = battlefield[start].printed else { return false }
        let seat = battlefield[start].controller
        if paying {
            guard let cost = battlefield[start].upCost, pay(seat, cost) else { return false }
        }
        guard let index = index(of: id) else { return false }
        let model = cards[real]
        battlefield[index].card = real
        battlefield[index].printed = nil
        battlefield[index].faceDown = false
        battlefield[index].types = model.types
        battlefield[index].basePower = model.power
        battlefield[index].baseToughness = model.toughness
        battlefield[index].baseKeywords = model.keywords
        battlefield[index].mana = model.mana
        if battlefield[index].megamorph { addCounters(index, 1) }
        touch(seat, real)
        note(seat, "otáčí lícem nahoru: \(model.name)")
        push(model.effects(.turnedFaceUp), controller: seat, source: id)
        refreshStatics()
        resolveStack()
        return true
    }

    /// Permanent dostane jiný model téže karty (úroveň Class, pás level up): typy, síla, odolnost, schopnosti, mana.
    /// Skutečná karta zůstává v `printed`, takže při odchodu z bojiště jde do zóny ona.
    func become(_ index: Int, model: EngineCard) {
        let real = battlefield[index].printed ?? battlefield[index].card
        cards.append(model)
        battlefield[index].card = cards.count - 1
        battlefield[index].printed = real
        battlefield[index].types = model.types
        battlefield[index].basePower = model.power
        battlefield[index].baseToughness = model.toughness
        battlefield[index].baseKeywords = model.keywords
        battlefield[index].mana = model.mana
    }

    /// Ne-lidská bytost, kterou hráč vlastní (CR 702.140a: cíl mutate).
    func canMutate(onto permanent: Permanent, seat: Int) -> Bool {
        permanent.owner == seat && permanent.controller == seat && permanent.isCreature && !permanent.faceDown
            && !cards[permanent.card].isType("human") && !permanent.has(.shroud)
    }

    /// Sloučení (CR 702.140c, 725): nahoru jde silnější bytost, sloučený permanent má schopnosti všech karet
    /// a zůstává tentýž objekt (bez nemoci z vyvolání, pokud ji neměl). `false` = cíl už neplatí, bytost přijde normálně.
    func mutate(_ card: Int, onto target: Int, controller: Int) -> Bool {
        guard let index = index(of: target), canMutate(onto: battlefield[index], seat: controller) else { return false }
        let current = cards[battlefield[index].card]
        let incoming = cards[card]
        let onTop = incoming.power + incoming.toughness >= current.power + current.toughness
        let previousTop = battlefield[index].printed ?? battlefield[index].card
        become(index, model: onTop ? incoming.merged(with: current) : current.merged(with: incoming))
        if onTop {
            // Token dospod: sloučený permanent už token není (CR 111.13 se týká jen horní části).
            if !battlefield[index].isToken { battlefield[index].mergedCards.append(previousTop) }
            battlefield[index].isToken = false
            battlefield[index].printed = card
        } else {
            battlefield[index].mergedCards.append(card)
        }
        note(controller, "\(incoming.name) mutuje na \(current.name) (\(onTop ? "nahoru" : "dospod"))")
        push(cards[battlefield[index].card].effects(.mutates), controller: controller, source: target)
        refreshStatics()
        return true
    }
}
