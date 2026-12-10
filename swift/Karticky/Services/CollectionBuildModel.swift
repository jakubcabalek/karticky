import Foundation
import KartickyCore
import Observation

/// „Co poskládám ze sbírky“: pro kandidáty na velitele ze sbírky (`CollectionBuild.candidates`, nejvýš 10)
/// stáhne stránky z EDHREC (cache na týden a 1 s mezi dotazy v `EdhrecClient`), spočítá plán a dohledá
/// chybějící karty na Scryfallu (cena dokoupení, výtisky do návrhu). Výsledky přibývají postupně.
/// Sbírku nikdy nemění: z plánu vzniká jen online návrh balíčku.
@MainActor @Observable
final class CollectionBuildModel {
    struct Result: Identifiable, Hashable {
        var candidate: CommanderCandidate
        var plan: CommanderPlan
        /// Výtisky chybějících karet ze Scryfallu podle id z EDHREC.
        var printings: [String: CardPrinting] = [:]
        /// Kolik stojí dokoupit, co chybí (nejlevnější euro cena; karty bez ceny se nepočítají).
        var price: Double?
        var id: String { candidate.id }
    }

    enum Phase: Equatable {
        case idle
        case loading(done: Int, total: Int)
        case loaded
        case failed
    }

    private(set) var phase = Phase.idle
    private(set) var results: [Result] = []
    /// Kandidáti, které EDHREC nezná.
    private(set) var unknown: [CommanderCandidate] = []
    private let preview: Bool

    init() {
        preview = false
    }

    /// Náhledy a snapshoty: hotové výsledky bez sítě.
    init(results: [Result]) {
        preview = true
        self.results = results
        phase = .loaded
    }

    /// Výsledky od nejvíc vlastněných karet.
    var sorted: [Result] {
        results.sorted { lhs, rhs in
            lhs.plan.ownedCount != rhs.plan.ownedCount
                ? lhs.plan.ownedCount > rhs.plan.ownedCount : lhs.candidate.card.name < rhs.candidate.card.name
        }
    }

    func load(_ collection: [CardEntry]) async {
        guard !preview else { return }
        let candidates = CollectionBuild.candidates(collection)
        let known = Set(results.map(\.id) + unknown.map(\.id))
        let todo = candidates.filter { !known.contains($0.id) }
        var failed = false
        for (index, candidate) in todo.enumerated() {
            phase = .loading(done: index, total: todo.count)
            do {
                guard let page = try await EdhrecClient.shared.page(commanders: [candidate.card.name]) else {
                    unknown.append(candidate)
                    continue
                }
                let plan = CollectionBuild.commanderPlan(page, commander: candidate.card.name, collection: collection)
                var result = Result(candidate: candidate, plan: plan)
                let found = try await ScryfallClient.shared.collection(result.plan.missing.map { .id($0.id) }).found
                result.printings = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let prices = found.compactMap(bestPrice)
                result.price = prices.isEmpty ? nil : prices.reduce(0, +)
                results.append(result)
            } catch {
                if Task.isCancelled { return }
                failed = true
            }
            if Task.isCancelled { return }
        }
        phase = failed && results.isEmpty ? .failed : .loaded
    }
}

extension AppModel {
    /// Online návrh balíčku s velitelem z plánu: velitel a karty ze sbírky (její výtisky), chybějící
    /// ze Scryfallu (ukážou se jako „chybí“ a jdou do Chci). Vrací id balíčku.
    func createDeck(from result: CollectionBuildModel.Result) -> String {
        let now = now
        let front = { (name: String) in (name.components(separatedBy: " // ").first ?? name).lowercased() }
        let mine = { (name: String) in self.library.collection.first { front($0.card.name) == front(name) }?.card }
        var main: [CardEntry] = []
        for card in result.plan.owned {
            if let printing = mine(card.name) { main = addCard(main, printing, now: now) }
        }
        for card in result.plan.missing {
            if let printing = result.printings[card.id] { main = addCard(main, printing, now: now) }
        }
        let commander = addCard([], result.candidate.card, now: now)
        return createDeck(
            named: String(localized: "\(result.candidate.card.name) ze sbírky"), format: .commander,
            kind: .online, boards: [.commander: commander, .main: main]
        )
    }

    /// Online návrh 60karetního balíčku z tématu: karty tématu (nejvýš 36, od nejlevnějších na manu)
    /// a základní země ze sbírky v barvách tématu.
    func createDeck(from theme: CollectionTheme) -> String {
        let now = now
        var main: [CardEntry] = []
        for card in theme.cards.prefix(CollectionBuild.themeSpells) { main = addCard(main, card, now: now) }
        for land in CollectionBuild.basicLands(for: theme.colors, in: library.collection) {
            main = addCard(main, land.card, quantity: land.quantity, now: now)
        }
        return createDeck(named: String(localized: "\(theme.title) ze sbírky"), format: .casual, kind: .online, boards: [.main: main])
    }
}
