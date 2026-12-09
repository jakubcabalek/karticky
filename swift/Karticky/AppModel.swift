import Foundation
import KartickyCore
import KartickyUI
import Observation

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

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    /// Zápis po posledním ťuknutí (docs/swiftui-plan.md, „Lokální data“).
    @ObservationIgnored var saveDelay: Duration = .milliseconds(400)

    init(store: LibraryStore, library: Library? = nil, clock: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.clock = clock
        self.library = library ?? emptyLibrary()
        isLoaded = library != nil
    }

    /// Načte uloženou knihovnu (jednou, při startu).
    func load() async {
        guard !isLoaded else { return }
        library = await store.load()
        isLoaded = true
    }

    /// „Teď“ jako v JavaScriptu (`toISOString`): „2026-11-17T14:00:00.123Z“.
    var now: String { Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(clock()) }

    func change(_ update: (inout Library) -> Void) {
        guard isLoaded else { return }
        let before = library
        var after = library
        update(&after)
        guard after != before else { return }
        library = recordDeletions(before, after, now: now)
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
        guard isLoaded else { return }
        try? await store.save(library)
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
