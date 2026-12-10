import Foundation
import KartickyCore
import KartickyUI
import Observation
#if canImport(UIKit)
import UIKit
#endif

/// Seznam v knihovně, do kterého karta patří.
enum LibraryList: String, Sendable {
    case collection, wishlist
}

/// Stav aplikace: knihovna a její ukládání. Každá změna jde přes `change`, které zapíše smazané
/// položky (pro synchronizaci, `recordDeletions`) a uloží knihovnu s krátkým zpožděním.
@MainActor @Observable
final class AppModel {
    private(set) var library: Library
    private(set) var isLoaded = false
    /// Uložená knihovna teď nejde přečíst (telefon ještě nebyl odemčen, chyba disku). Nic se neukládá
    /// a načtení se zkusí znovu, až budou data dostupná nebo se aplikace vrátí do popředí.
    private(set) var loadFailed = false

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    /// Poslední rozběhnutý zápis. Zápisy jdou za sebou, starší nikdy nepřepíše novější.
    @ObservationIgnored private var lastWrite: Task<Void, Never>?
    /// Knihovna se od posledního zápisu změnila.
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var retryObservers: [NSObjectProtocol] = []
    /// Zápis po posledním ťuknutí (docs/swiftui-plan.md, „Lokální data“).
    @ObservationIgnored var saveDelay: Duration = .milliseconds(400)

    init(store: LibraryStore, library: Library? = nil, clock: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.clock = clock
        self.library = library ?? emptyLibrary()
        isLoaded = library != nil
    }

    /// Načte uloženou knihovnu (jednou, při startu). Když to nejde, knihovna zůstane nenačtená
    /// (nic se neuloží) a načtení se zopakuje samo.
    func load() async {
        guard !isLoaded else { return }
        if let loading { return await loading.value }
        let task = Task { await loadOnce() }
        loading = task
        await task.value
        loading = nil
    }

    private func loadOnce() async {
        do {
            library = try await store.load()
            isLoaded = true
            loadFailed = false
            stopRetrying()
        } catch {
            loadFailed = true
            retryLater()
        }
    }

    /// Další pokus, až iOS zpřístupní chráněná data (první odemčení) nebo se aplikace vrátí do popředí.
    private func retryLater() {
        #if canImport(UIKit)
        guard retryObservers.isEmpty else { return }
        let center = NotificationCenter.default
        let names = [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.didBecomeActiveNotification]
        retryObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.load() }
            }
        }
        #endif
    }

    private func stopRetrying() {
        for observer in retryObservers { NotificationCenter.default.removeObserver(observer) }
        retryObservers = []
    }

    /// „Teď“ jako v JavaScriptu (`toISOString`): „2026-11-17T14:00:00.123Z“.
    var now: String { isoString(clock()) }

    func change(_ update: (inout Library) -> Void) {
        guard isLoaded else { return }
        let before = library
        var after = library
        update(&after)
        guard after != before else { return }
        library = recordDeletions(before, after, now: now)
        isDirty = true
        scheduleSave()
    }

    /// Knihovna spojená s účtem (synchronizace). Bez `recordDeletions`: co zmizelo, smazalo jiné
    /// zařízení a jeho záznam o smazání už v knihovně je (jako `setLibrary(merged)` v App.tsx).
    func applySynced(_ synced: Library) {
        guard isLoaded, synced != library else { return }
        library = synced
        isDirty = true
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let delay = saveDelay
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.saveNow()
        }
    }

    /// Okamžitý zápis (aplikace jde do pozadí). Nenačtená knihovna se nikdy neukládá:
    /// prázdná výchozí by přepsala uložená data.
    func saveNow() async {
        pendingSave?.cancel()
        pendingSave = nil
        guard isLoaded, isDirty else {
            // Nic nového; počká se jen na zápis, který už běží.
            await lastWrite?.value
            return
        }
        isDirty = false
        let snapshot = library
        let store = store
        let previous = lastWrite
        let write = Task { [weak self] in
            await previous?.value
            let background = BackgroundWork(name: "Uložení knihovny")
            do {
                try await store.save(snapshot)
            } catch {
                // Zápis selhal (plný disk…): knihovna zůstane neuložená a zkusí se při další příležitosti.
                self?.isDirty = true
            }
            background.end()
        }
        lastWrite = write
        await write.value
    }

    // MARK: - Akce

    func entries(_ list: LibraryList) -> [CardEntry] {
        list == .collection ? library.collection : library.wishlist
    }

    func add(_ card: CardPrinting, to list: LibraryList, finish: Finish = .nonfoil, quantity: Int = 1) {
        let now = now
        change { library in
            switch list {
            case .collection: library.collection = addCard(library.collection, card, quantity: quantity, finish: finish, now: now)
            case .wishlist: library.wishlist = addCard(library.wishlist, card, quantity: quantity, finish: finish, now: now)
            }
        }
    }

    func setQuantity(_ key: String, in list: LibraryList, to quantity: Int) {
        change { library in
            switch list {
            case .collection: library.collection = KartickyCore.setQuantity(library.collection, key, quantity)
            case .wishlist: library.wishlist = KartickyCore.setQuantity(library.wishlist, key, quantity)
            }
        }
    }

    /// Jiný tisk nebo provedení řádku Sbírky (počet zůstane). Vrátí klíč, pod kterým řádek teď je.
    @discardableResult
    func changePrinting(_ key: String, to card: CardPrinting, finish: Finish) -> String {
        change { library in
            library.collection = changeEntryPrinting(library.collection, key: key, to: card, finish: finish)
        }
        let newKey = entryKey(card.id, finish)
        return library.collection.contains { $0.key == newKey } ? newKey : key
    }

    func remove(_ key: String, from list: LibraryList) {
        setQuantity(key, in: list, to: 0)
    }

    func setTargetPrice(_ key: String, to target: Double?) {
        change { $0.wishlist = KartickyCore.setTargetPrice($0.wishlist, key, target) }
    }

    // MARK: - Šanony, stav, import, výměna

    /// Změna řádků jednoho seznamu (šanony, stav karty, import).
    func update(_ list: LibraryList, _ transform: ([CardEntry]) -> [CardEntry]) {
        change { library in
            switch list {
            case .collection: library.collection = transform(library.collection)
            case .wishlist: library.wishlist = transform(library.wishlist)
            }
        }
    }

    /// Zapíše spárované řádky z CSV.
    func applyImport(_ matches: [ImportMatch], to list: LibraryList) {
        let now = now
        update(list) { KartickyCore.applyImport($0, matches, now: now) }
    }

    /// Obnova ze zálohy: spojí se s tím, co v telefonu je (nic se nesmaže, u stejné karty platí telefon).
    func restore(_ backup: Library) {
        change { $0 = mergeLibraries($0, backup) }
    }

    /// Výměna je domluvená: moje karty ze sbírky odejdou, ty druhé přibudou (do šanonu `binder`).
    func complete(_ trade: Trade, binder: String?) {
        let now = now
        change { $0 = completeTrade($0, trade, now: now, binder: binder) }
    }

    /// Karta z wishlistu je koupená: přesune se do sbírky.
    func markAcquired(_ key: String) {
        let now = now
        change { $0 = markWishAcquired($0, key, now: now) }
    }
}

/// Zápis dokončí i aplikace, která právě odešla do pozadí: iOS jí dá pár sekund navíc.
@MainActor
private final class BackgroundWork {
    #if canImport(UIKit)
    private var identifier = UIBackgroundTaskIdentifier.invalid
    #endif

    init(name: String) {
        #if canImport(UIKit)
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
        #endif
    }

    func end() {
        #if canImport(UIKit)
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
        #endif
    }
}

#if DEBUG
extension AppModel {
    /// Model pro náhledy a snapshoty: knihovna v paměti, pevné „teď“.
    static func preview(_ library: Library = .sample) -> AppModel {
        AppModel(
            store: MemoryLibraryStore(library), library: library,
            clock: { Date(timeIntervalSince1970: 1_794_916_800) }
        )
    }
}
#endif
