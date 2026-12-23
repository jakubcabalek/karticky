import Foundation
import KartickyCore
import Observation

/// Stav skenování: živá kamera → přečtená karta (`LiveScanner`) → fronta na dohledání (`identifyScan` +
/// ScryfallClient) → dávka. Dohledává se na pozadí, kamera mezitím čte další kartu.
/// Dávka se po každé změně uloží na disk (`karticky-scan-batch-v1.json`), takže přežije zavření
/// aplikace; do knihovny se zapíše až tlačítkem Hotovo. V rychlém režimu (`ScanTarget.quick`) se každá
/// karta zapíše do knihovny hned a sken se nikdy nezastaví; uživatel vidí jen potvrzení.
@MainActor @Observable
final class ScanController {
    private(set) var batch: ScanBatch
    /// Karta v panelu dole: poslední přidaná, nebo starší vybraná k opravě.
    private(set) var lastItemId: String?
    /// Přečtená karta se právě dohledává na Scryfallu.
    private(set) var isIdentifying = false
    /// Karta v záběru, ale nejde přečíst (nápověda „Přibliž kartu“).
    private(set) var hint: String?
    private(set) var cameraDenied = false
    /// Karta je uložená a leží pořád v rámečku („Uloženo · přilož další“). Jiná karta jde položit rovnou
    /// na ni, další kus stejné až po vyndání.
    private(set) var waitingForRemoval = false
    /// Pro které karty se právě načítají jiné tisky (Jiná edice).
    private(set) var loadingAlternatives: Set<String> = []

    @ObservationIgnored private var live = LiveScanner()
    /// Přečtené karty, které čekají na dohledání, v pořadí skenování.
    @ObservationIgnored private var pending: [LiveRead] = []
    /// Zvýší se při zahození dávky: karta dohledaná až potom už do nové nepatří.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private let lookup: ScanLookup
    @ObservationIgnored private let store: ScanBatchStore
    @ObservationIgnored private let clock: @Sendable () -> Date
    /// Po jak dlouhé době se dohledání opakuje, když nejde síť.
    @ObservationIgnored private let retryDelays: [Duration]
    @ObservationIgnored private var unreadableSince: Date?
    /// Do kdy zůstane vidět zpráva z `showHint` (snímky ji jinak hned smažou).
    @ObservationIgnored private var hintUntil: Date?
    /// Knihovna pro rychlý režim (zápis hned po naskenování). Nastaví obrazovka skenu.
    @ObservationIgnored weak var model: AppModel?
    /// Balíček, který založil rychlý sken do nového balíčku (na konci dostane velitele).
    @ObservationIgnored private(set) var quickDeckId: String?

    init(
        lookup: ScanLookup = .scryfall, store: ScanBatchStore = FileScanBatchStore(), batch: ScanBatch? = nil,
        retryDelays: [Duration] = [.seconds(1), .seconds(3)], clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.lookup = lookup.cached()
        self.retryDelays = retryDelays
        self.store = store
        self.clock = clock
        let startedAt = isoString(clock())
        self.batch = batch ?? store.load() ?? ScanBatch(target: store.lastTarget ?? .ask, startedAt: startedAt)
        lastItemId = self.batch.items.last?.id
    }

    private var now: String { isoString(clock()) }

    var lastItem: ScanItem? { batch.items.first { $0.id == lastItemId } }
    /// V režimu „Zeptat se“ čeká karta na výběr cíle; kamera mezitím další kartu nebere.
    var waitingForChoice: ScanItem? { batch.waiting.last }
    /// Kamera nic nebere, dokud je karta zvětšená přes celou obrazovku (CardZoom.swift).
    @ObservationIgnored var paused = false

    // MARK: - Kamera

    func handle(_ frame: CameraFrame) {
        guard !paused, waitingForChoice == nil else { return }
        // Když se u každé karty vybírá cíl, čeká se i na dohledání.
        if batch.target == .ask, isIdentifying { return }
        let sighting = ScanSighting(lines: frame.lines, art: frame.art, cardInFrame: frame.cardFound)
        let read = live.see(sighting, now: clock().timeIntervalSinceReferenceDate)
        if !live.isLocked || read != nil { waitingForRemoval = false }
        updateHint(frame: frame, recognised: sighting.isReadable)
        guard let read else { return }
        pending.append(read)
        if !isIdentifying {
            isIdentifying = true
            Task { await identifyPending() }
        }
    }

    func cameraWasDenied() { cameraDenied = true }

    /// Krátká zpráva přes rámeček (svítilna nejde zapnout apod.).
    func showHint(_ text: String) {
        hint = text
        hintUntil = clock().addingTimeInterval(3)
    }

    private func updateHint(frame: CameraFrame, recognised: Bool) {
        if let hintUntil, clock() < hintUntil { return }
        if recognised || !frame.cardFound {
            unreadableSince = nil
            hint = nil
            return
        }
        let since = unreadableSince ?? clock()
        unreadableSince = since
        if clock().timeIntervalSince(since) > 2 { hint = "Přibliž kartu, ať je jméno čitelné" }
    }

    private func identifyPending() async {
        while !pending.isEmpty {
            let read = pending.removeFirst()
            let session = session
            let result = await lookUp(read.reading)
            guard session == self.session else { continue }
            // Karta je pořád ta, na kterou je skener zamčený (mezitím se nepřečetla další).
            let isCurrent = pending.isEmpty && live.isLocked
            guard let card = result.printing else {
                showHint(
                    result.offline ? "Nejde internet. Karta se neuložila, zkus ji znovu."
                        : "Kartu se nepodařilo najít. Zkus ji natočit k světlu."
                )
                if isCurrent { live.reset() }
                continue
            }
            if isCurrent { live.learn(card) }
            if read.onTop, let previous = batch.items.last?.card, isSameCard(previous, card) {
                // Jen chybné čtení karty, která už uložená je.
                waitingForRemoval = isCurrent
                continue
            }
            add(result)
            waitingForRemoval = isCurrent
        }
        isIdentifying = false
    }

    private func isSameCard(_ lhs: CardPrinting, _ rhs: CardPrinting) -> Bool {
        lhs.oracleId != nil ? lhs.oracleId == rhs.oracleId : lhs.name == rhs.name
    }

    /// Dohledá kartu; když nejde síť, zkusí to za chvíli znovu.
    private func lookUp(_ reading: ScanReading) async -> ScanIdentification {
        var result = await identifyScan(reading, preferredLanguages: batch.preferredLanguages, lookup: lookup)
        for delay in retryDelays where result.offline {
            try? await Task.sleep(for: delay)
            result = await identifyScan(reading, preferredLanguages: batch.preferredLanguages, lookup: lookup)
        }
        return result
    }

    private func add(_ result: ScanIdentification) {
        guard let item = batch.add(result, id: UUID().uuidString, now: now) else { return }
        hint = nil
        lastItemId = item.id
        if batch.target.isQuick { writeQuick(item.id) }
        save()
    }

    /// Karty přečtené z fotek (PhotoScanButton): každá jde do dávky, i stejná víckrát (na fotce bývá víc kusů).
    /// Vrátí, kolik se jich přidalo a kolik se nepodařilo najít.
    func addFromPhoto(_ frames: [CameraFrame]) async -> (added: Int, missed: Int) {
        isIdentifying = true
        defer { isIdentifying = false }
        var added = 0
        for frame in frames {
            let result = await lookUp(ScanReading(lines: frame.lines, art: frame.art))
            guard result.printing != nil else { continue }
            add(result)
            added += 1
        }
        return (added, frames.count - added)
    }

    // MARK: - Úpravy dávky

    func setTarget(_ target: ScanTarget) {
        batch.target = target
        // Příští sken začne ve stejném režimu (rychlý do Sbírky, nebo ptát se u každé karty).
        store.lastTarget = target
        save()
    }

    /// „Skenuju foily“: karty, u kterých foil nejde poznat, se uloží jako foil.
    func setScanningFoils(_ on: Bool) {
        batch.scanningFoils = on ? true : nil
        save()
    }

    func choose(_ destination: ScanDestination, for id: String) {
        batch.update(id) { $0.destination = destination }
        save()
    }

    /// Ukáže v panelu starší kartu, ať jde opravit.
    func select(_ id: String) { lastItemId = id }

    /// Víc kusů stejné karty bez skenování každého zvlášť.
    func setQuantity(_ quantity: Int, for id: String) {
        rewriting(id) { $0.update(id) { $0.quantity = max(1, quantity) } }
    }

    func toggleFoil(_ id: String) {
        rewriting(id) { $0.update(id) { $0.finish = $0.finish == .foil ? .nonfoil : .foil } }
    }

    func replace(_ id: String, with card: CardPrinting) {
        rewriting(id) { $0.replace(id, with: card) }
    }

    /// „Jiná edice“ u karty bez nabídky (přesně přečtená podle sběratelského čísla): všechny
    /// tisky stejné karty ze Scryfallu. Vrátí, kolik jiných tisků je; chyba sítě se vyhodí.
    @discardableResult
    func loadAlternatives(_ id: String) async throws -> Int {
        guard let item = batch.items.first(where: { $0.id == id }) else { return 0 }
        guard item.alternatives.isEmpty else { return item.alternatives.count }
        loadingAlternatives.insert(id)
        defer { loadingAlternatives.remove(id) }
        let found = try await lookup.printings(item.card)
        let current = batch.items.first { $0.id == id }?.card ?? item.card
        let others = sortedAlternatives(found.filter { $0.id != current.id }, like: current)
        batch.update(id) { $0.alternatives = others }
        save()
        return others.count
    }

    /// Změna karty; v rychlém režimu se zápis v knihovně vezme zpět a zapíše znovu.
    private func rewriting(_ id: String, _ change: (inout ScanBatch) -> Void) {
        let quick = batch.target.isQuick
        if quick { unwriteQuick(id) }
        change(&batch)
        if quick { writeQuick(id) }
        save()
    }

    func confirm(_ id: String) {
        batch.update(id) { $0.checkReason = nil }
        save()
    }

    /// „Vrátit“: karta z dávky pryč (špatně přečtená nebo omylem).
    func remove(_ id: String) {
        if batch.target.isQuick { unwriteQuick(id) }
        batch.remove(id)
        if lastItemId == id { lastItemId = batch.items.last?.id }
        // Skener zůstává zamčený, dokud karta neopustí rámeček; jinak by se hned přečetla znovu.
        waitingForRemoval = false
        save()
    }

    /// Zapíše dávku do knihovny a začne novou.
    func finish(into model: AppModel, deckName: String, commanderItemId: String?, alsoToCollection: Bool) -> String {
        let deckId = UUID().uuidString
        model.applyScan(batch, newDeckId: deckId, deckName: deckName, commanderItemId: commanderItemId, alsoToCollection: alsoToCollection)
        discard()
        return deckId
    }

    /// Konec rychlého skenu: karty už v knihovně jsou; nový balíček dostane velitele a dávka se vyprázdní.
    /// Vrátí id balíčku, který rychlý sken založil a má v něm karty.
    @discardableResult
    func finishQuick() -> String? {
        let created = batch.items.isEmpty ? nil : quickDeckId
        if let deckId = quickDeckId, let model {
            let items = batch.items
            let now = now
            model.change { $0 = finishQuickScanDeck($0, deckId: deckId, items: items, now: now) }
        }
        discard()
        return created
    }

    func discard() {
        // Další rychlý sken do nového balíčku založí zase nový balíček.
        let target: ScanTarget = quickDeckId.map { batch.target == .quick(.deck($0)) } == true ? .quick(.newDeck) : batch.target
        quickDeckId = nil
        batch = ScanBatch(target: target, startedAt: now)
        lastItemId = nil
        live = LiveScanner()
        pending = []
        session += 1
        waitingForRemoval = false
        store.clear()
    }

    private func save() {
        store.save(batch)
    }

    // MARK: - Rychlý režim

    private func writeQuick(_ id: String) {
        guard let model, var item = batch.items.first(where: { $0.id == id }) else { return }
        let now = now
        if item.destination == .newDeck {
            let deckId = UUID().uuidString
            model.change { $0 = createQuickScanDeck($0, id: deckId, now: now) }
            quickDeckId = deckId
            batch.target = .quick(.deck(deckId))
            batch.update(id) { $0.destination = .deck(deckId) }
            item.destination = .deck(deckId)
        }
        model.change { $0 = applyScanItem($0, item, now: now) }
    }

    private func unwriteQuick(_ id: String) {
        guard let model, let item = batch.items.first(where: { $0.id == id }) else { return }
        let now = now
        model.change { $0 = unapplyScanItem($0, item, now: now) }
    }
}

extension AppModel {
    func applyScan(_ batch: ScanBatch, newDeckId: String, deckName: String, commanderItemId: String?, alsoToCollection: Bool) {
        let now = now
        change { library in
            library = applyScanBatch(
                library, batch, newDeckId: newDeckId, deckName: deckName, commanderItemId: commanderItemId,
                alsoToCollection: alsoToCollection, now: now
            )
        }
    }
}

extension ScanLookup {
    /// Rozpoznání přes Scryfall: přesné jméno ve všech jazycích, pak volné hledání slov jména.
    /// Karty jdou přes `parseScanCard`: ilustrátor, rok vydání a provedení určí edici a foil.
    static let scryfall = ScanLookup(
        bySetNumber: { set, number, lang in
            var url = scryfallAPI.appending(path: "cards").appending(path: set.lowercased()).appending(path: number)
            if let lang, !lang.isEmpty { url = url.appending(path: lang.lowercased()) }
            return try await fetchCard(url).map(parseScanCard)
        },
        byName: { name, exact, lang in
            let quoted = name.replacingOccurrences(of: "\"", with: "")
            let language = "lang:" + (lang ?? "any")
            let query = exact ? "!\"\(quoted)\" \(language)" : "\(quoted) \(language)"
            let url = scryfallAPI.appending(path: "cards/search").appending(queryItems: [
                URLQueryItem(name: "q", value: query), URLQueryItem(name: "unique", value: "prints"),
                URLQueryItem(name: "include_multilingual", value: "true"),
                URLQueryItem(name: "order", value: "released"), URLQueryItem(name: "dir", value: "desc")
            ])
            let body = try await fetchCard(url)
            return (body?["data"]?.arrayValue ?? []).map(parseScanCard)
        },
        fuzzy: { name in
            let url = scryfallAPI.appending(path: "cards/named").appending(queryItems: [URLQueryItem(name: "fuzzy", value: name)])
            return try await fetchCard(url).map(parseScanCard)
        },
        printings: { card in
            // Všechny tisky ve všech jazycích; bez oracle id aspoň podle přesného anglického jména.
            let query = card.oracleId.map { "oracleid:\($0)" } ?? "!\"\(card.name.replacingOccurrences(of: "\"", with: ""))\""
            var result: [CardPrinting] = []
            var next: URL? = scryfallAPI.appending(path: "cards/search").appending(queryItems: [
                URLQueryItem(name: "q", value: "\(query) lang:any"), URLQueryItem(name: "unique", value: "prints"),
                URLQueryItem(name: "include_multilingual", value: "true"), URLQueryItem(name: "include_extras", value: "true"),
                URLQueryItem(name: "order", value: "released"), URLQueryItem(name: "dir", value: "desc")
            ])
            var page = 0
            while let url = next, page < 4 {
                guard let body = try await ScryfallClient.shared.get(url) else { break }
                result += (body["data"]?.arrayValue ?? []).map(parseScanCard)
                next = body["has_more"] == .bool(true) ? body["next_page"]?.stringValue.flatMap(URL.init(string:)) : nil
                page += 1
            }
            return result
        },
        byId: { id in
            try await fetchCard(scryfallAPI.appending(path: "cards").appending(path: id)).map(parseScanCard)
        }
    )
}

/// Dotaz, kterému Scryfall nerozumí (400, 422: samé interpunkce z OCR), je „nic“, ne výpadek sítě.
private func fetchCard(_ url: URL) async throws -> JSONValue? {
    do {
        return try await ScryfallClient.shared.get(url)
    } catch ScryfallClient.Failure.status(let code) where (400..<500).contains(code) && code != 429 {
        return nil
    }
}

// swiftlint:disable:next force_unwrapping
private let scryfallAPI = URL(string: "https://api.scryfall.com")!
