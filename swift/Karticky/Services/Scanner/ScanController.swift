import Foundation
import KartickyCore
import Observation

/// Stav skenování: živá kamera → rozpoznání (KartickyCore `identifyScan` + ScryfallClient) → dávka.
/// Dávka se po každé změně uloží na disk (`karticky-scan-batch-v1.json`), takže přežije zavření
/// aplikace; do knihovny se zapíše až tlačítkem Hotovo.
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

    init(
        lookup: ScanLookup = .scryfall, store: ScanBatchStore = FileScanBatchStore(), batch: ScanBatch? = nil,
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.lookup = lookup
        self.store = store
        self.clock = clock
        let startedAt = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(clock())
        self.batch = batch ?? store.load() ?? ScanBatch(startedAt: startedAt)
        lastItemId = self.batch.items.last?.id
    }

    private var now: String { Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(clock()) }

    var lastItem: ScanItem? { batch.items.first { $0.id == lastItemId } }
    /// V režimu „Zeptat se“ čeká karta na výběr cíle; kamera mezitím další kartu nebere.
    var waitingForChoice: ScanItem? { batch.waiting.last }

    // MARK: - Kamera

    func handle(_ frame: CameraFrame) {
        guard !isIdentifying, waitingForChoice == nil else { return }
        let seen = recogniseFrame(lines: frame.lines)
        let step = liveStep(live, key: seen.key, strength: seen.strength, now: clock().timeIntervalSinceReferenceDate)
        live = step.state
        updateHint(frame: frame, recognised: seen.key != nil)
        if step.accept {
            Task { await identify(frame.lines) }
        }
    }

    func cameraWasDenied() { cameraDenied = true }

    private func updateHint(frame: CameraFrame, recognised: Bool) {
        if recognised || !frame.cardFound {
            unreadableSince = nil
            hint = nil
            return
        }
        let since = unreadableSince ?? clock()
        unreadableSince = since
        if clock().timeIntervalSince(since) > 2 { hint = "Přibliž kartu, ať je jméno čitelné" }
    }

    private func identify(_ lines: [String]) async {
        isIdentifying = true
        defer { isIdentifying = false }
        let result = await identifyScan(lines: lines, preferredLanguages: batch.preferredLanguages, lookup: lookup)
        guard result.status != .notFound, let card = result.printing else {
            hint = "Kartu se nepodařilo najít. Zkus ji natočit k světlu."
            // Ať jde stejnou kartu zkusit hned znovu.
            live.accepted = nil
            return
        }
        guard !batch.isRepeat(card, at: clock()) else { return }
        hint = nil
        if let item = batch.add(result, id: UUID().uuidString, now: now) {
            lastItemId = item.id
        }
        save()
    }

    // MARK: - Úpravy dávky

    func setTarget(_ target: ScanTarget) {
        batch.target = target
        save()
    }

    func choose(_ destination: ScanDestination, for id: String) {
        batch.update(id) { $0.destination = destination }
        save()
    }

    func toggleFoil(_ id: String) {
        batch.update(id) { $0.finish = $0.finish == .foil ? .nonfoil : .foil }
        save()
    }

    func replace(_ id: String, with card: CardPrinting) {
        batch.replace(id, with: card)
        save()
    }

    func confirm(_ id: String) {
        batch.update(id) { $0.checkReason = nil }
        save()
    }

    /// „Vrátit“: karta z dávky pryč (špatně přečtená nebo omylem).
    func remove(_ id: String) {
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

    func discard() {
        batch = ScanBatch(target: batch.target, startedAt: now)
        lastItemId = nil
        live = LiveScanState()
        store.clear()
    }

    private func save() {
        store.save(batch)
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
    static let scryfall = ScanLookup(
        bySetNumber: { set, number, lang in try await ScryfallClient.shared.card(set: set, number: number, lang: lang) },
        byName: { name, exact, lang in
            let quoted = name.replacingOccurrences(of: "\"", with: "")
            let language = "lang:" + (lang ?? "any")
            let query = exact ? "!\"\(quoted)\" \(language)" : "\(quoted) \(language)"
            return try await ScryfallClient.shared.search(query, unique: .prints, multilingual: true, order: "released", direction: "desc")
        },
        fuzzy: { name in try await ScryfallClient.shared.named(fuzzy: name) }
    )
}

// MARK: - Uložení dávky

protocol ScanBatchStore: Sendable {
    func load() -> ScanBatch?
    func save(_ batch: ScanBatch)
    func clear()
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
}

/// Dávka jen v paměti: náhledy a testy.
final class MemoryScanBatchStore: ScanBatchStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ScanBatch?

    init(_ batch: ScanBatch? = nil) { stored = batch }

    func load() -> ScanBatch? { lock.withLock { stored } }
    func save(_ batch: ScanBatch) { lock.withLock { stored = batch } }
    func clear() { lock.withLock { stored = nil } }
}
