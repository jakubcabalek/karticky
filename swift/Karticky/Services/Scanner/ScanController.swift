import Foundation
import KartickyCore
import Observation

/// Stav skenování: živá kamera → rozpoznání (KartickyCore `identifyScan` + ScryfallClient) → dávka.
/// Dávka se po každé změně uloží na disk (`karticky-scan-batch-v1.json`), takže přežije zavření
/// aplikace; do knihovny se zapíše až tlačítkem Hotovo. V rychlém režimu (`ScanTarget.quick`) se každá
/// karta zapíše do knihovny hned a sken se nikdy nezastaví; uživatel vidí jen potvrzení.
@MainActor @Observable
final class ScanController {
    private(set) var batch: ScanBatch
    /// Poslední přidaná karta (panel dole).
    private(set) var lastItemId: String?
    /// Právě se hledá na Scryfallu.
    private(set) var isIdentifying = false
    /// Karta v záběru, ale nejde přečíst (nápověda „Přibliž kartu“).
    private(set) var hint: String?
    private(set) var cameraDenied = false

    @ObservationIgnored private var live = LiveScanState()
    @ObservationIgnored private let lookup: ScanLookup
    @ObservationIgnored private let store: ScanBatchStore
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var unreadableSince: Date?
    /// Do kdy zůstane vidět zpráva z `showHint` (snímky ji jinak hned smažou).
    @ObservationIgnored private var hintUntil: Date?
    /// Knihovna pro rychlý režim (zápis hned po naskenování). Nastaví obrazovka skenu.
    @ObservationIgnored weak var model: AppModel?
    /// Balíček, který založil rychlý sken do nového balíčku (na konci dostane velitele).
    @ObservationIgnored private(set) var quickDeckId: String?

    init(
        lookup: ScanLookup = .scryfall, store: ScanBatchStore = FileScanBatchStore(), batch: ScanBatch? = nil,
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.lookup = lookup
        self.store = store
        self.clock = clock
        let startedAt = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(clock())
        self.batch = batch ?? store.load() ?? ScanBatch(target: store.lastTarget ?? .ask, startedAt: startedAt)
        lastItemId = self.batch.items.last?.id
    }

    private var now: String { Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(clock()) }

    var lastItem: ScanItem? { batch.items.first { $0.id == lastItemId } }
    /// V režimu „Zeptat se“ čeká karta na výběr cíle; kamera mezitím další kartu nebere.
    var waitingForChoice: ScanItem? { batch.waiting.last }
    /// Kamera nic nebere, dokud je karta zvětšená přes celou obrazovku (CardZoom.swift).
    @ObservationIgnored var paused = false

    // MARK: - Kamera

    func handle(_ frame: CameraFrame) {
        guard !isIdentifying, waitingForChoice == nil, !paused else { return }
        let seen = recogniseFrame(lines: frame.lines)
        let step = liveStep(live, key: seen.key, strength: seen.strength, now: clock().timeIntervalSinceReferenceDate)
        live = step.state
        updateHint(frame: frame, recognised: seen.key != nil)
        if step.accept {
            Task { await identify(frame.lines) }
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

    /// Rozpozná kartu z přečtených řádků a přidá ji do dávky; `true`, když se přidala.
    /// `fromPhoto`: stejná karta hned po sobě se nebere jako opakované čtení (na fotce bývá víc kusů).
    @discardableResult
    private func identify(_ lines: [String], fromPhoto: Bool = false) async -> Bool {
        isIdentifying = true
        defer { isIdentifying = false }
        let result = await identifyScan(lines: lines, preferredLanguages: batch.preferredLanguages, lookup: lookup)
        guard result.status != .notFound, let card = result.printing else {
            if !fromPhoto { hint = "Kartu se nepodařilo najít. Zkus ji natočit k světlu." }
            // Ať jde stejnou kartu zkusit hned znovu.
            live.accepted = nil
            return false
        }
        guard fromPhoto || !batch.isRepeat(card, at: clock()) else { return false }
        hint = nil
        var added = false
        if let item = batch.add(result, id: UUID().uuidString, now: now) {
            lastItemId = item.id
            added = true
            if batch.target.isQuick { writeQuick(item.id) }
        }
        save()
        return added
    }

    /// Karty přečtené z fotek (PhotoScanButton): každá jde do dávky stejně jako z kamery.
    /// Vrátí, kolik se jich přidalo a kolik se nepodařilo najít.
    func addFromPhoto(_ frames: [CameraFrame]) async -> (added: Int, missed: Int) {
        var added = 0
        for frame in frames {
            let found = await identify(frame.lines, fromPhoto: true)
            added += found ? 1 : 0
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

    func toggleFoil(_ id: String) {
        rewriting(id) { $0.update(id) { $0.finish = $0.finish == .foil ? .nonfoil : .foil } }
    }

    func replace(_ id: String, with card: CardPrinting) {
        rewriting(id) { $0.replace(id, with: card) }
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
        live = LiveScanState()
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
    func finishQuick() {
        if let deckId = quickDeckId, let model {
            let items = batch.items
            let now = now
            model.change { $0 = finishQuickScanDeck($0, deckId: deckId, items: items, now: now) }
        }
        discard()
    }

    func discard() {
        // Další rychlý sken do nového balíčku založí zase nový balíček.
        let target: ScanTarget = quickDeckId.map { batch.target == .quick(.deck($0)) } == true ? .quick(.newDeck) : batch.target
        quickDeckId = nil
        batch = ScanBatch(target: target, startedAt: now)
        lastItemId = nil
        live = LiveScanState()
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
            return try await ScryfallClient.shared.get(url).map(parseScanCard)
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
            let body = try await ScryfallClient.shared.get(url)
            return (body?["data"]?.arrayValue ?? []).map(parseScanCard)
        },
        fuzzy: { name in
            let url = scryfallAPI.appending(path: "cards/named").appending(queryItems: [URLQueryItem(name: "fuzzy", value: name)])
            return try await ScryfallClient.shared.get(url).map(parseScanCard)
        }
    )
}

// swiftlint:disable:next force_unwrapping
private let scryfallAPI = URL(string: "https://api.scryfall.com")!

// MARK: - Uložení dávky

protocol ScanBatchStore: Sendable {
    func load() -> ScanBatch?
    func save(_ batch: ScanBatch)
    func clear()
    /// Naposledy zvolený režim skenu (přežije dokončení dávky).
    var lastTarget: ScanTarget? { get nonmutating set }
}

/// Rozdělaná dávka v `Application Support/karticky-scan-batch-v1.json`.
struct FileScanBatchStore: ScanBatchStore {
    let url: URL

    init(directory: URL? = nil) {
        let support = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appending(path: "karticky-scan-batch-v1.json")
    }

    func load() -> ScanBatch? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ScanBatch.self, from: data)
    }

    func save(_ batch: ScanBatch) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(batch).write(to: url, options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }

    var lastTarget: ScanTarget? {
        get {
            UserDefaults.standard.data(forKey: "karticky-scan-target").flatMap { try? JSONDecoder().decode(ScanTarget.self, from: $0) }
        }
        nonmutating set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "karticky-scan-target")
        }
    }
}

/// Dávka jen v paměti: náhledy a testy.
final class MemoryScanBatchStore: ScanBatchStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ScanBatch?
    private var target: ScanTarget?

    init(_ batch: ScanBatch? = nil) { stored = batch }

    func load() -> ScanBatch? { lock.withLock { stored } }
    func save(_ batch: ScanBatch) { lock.withLock { stored = batch } }
    func clear() { lock.withLock { stored = nil } }
    var lastTarget: ScanTarget? {
        get { lock.withLock { target } }
        set { lock.withLock { target = newValue } }
    }
}
