import Foundation
import KartickyCore
import Observation

/// „Hodí se k balíčku“: stáhne stránky karet z EDHREC pro karty balíčku (nejvýš `Synergy.maxSources`,
/// s odstupem 1 s a cache na týden v `EdhrecClient`), sečte návrhy a dohledá k nim karty na Scryfallu
/// (barvy, legalita, typ). Stažené stránky si pamatuje, takže po přidání karty se stahuje jen stránka nové karty.
/// Když návrhů z EDHREC zbude málo, přidá záložní hledání na Scryfallu (kmen tvorů, schopnost).
@MainActor @Observable
final class DeckSuggestionsModel {
    enum Phase: Equatable {
        case idle
        /// Stahuje stránky z EDHREC (hotovo/celkem), nebo dohledává karty (`total` 0).
        case loading(done: Int, total: Int)
        case loaded
        case failed
    }

    /// Málo návrhů z EDHREC: pak i záložní hledání na Scryfallu.
    static let fallbackBelow = 8

    private(set) var phase = Phase.idle
    private(set) var suggestions: [SynergySuggestion] = []
    /// Karty ze Scryfallu podle `synergyKey` jména.
    private(set) var cards: [String: CardPrinting] = [:]
    private var pages: [String: EdhrecCardPage] = [:]
    private var unknownPages: Set<String> = []
    private var unknownCards: Set<String> = []
    private var fallbackResults: [String: [CardPrinting]] = [:]
    private let preview: Bool

    init() {
        preview = false
    }

    /// Náhledy a snapshoty: hotové návrhy bez sítě.
    init(suggestions: [SynergySuggestion], cards: [CardPrinting]) {
        preview = true
        self.suggestions = suggestions
        self.cards = Dictionary(cards.map { (synergyKey($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        phase = .loaded
    }

    /// Návrhy pro balíček, seskupené podle typu (nejdřív karty ze sbírky).
    func groups(_ deck: Deck, collection: [CardEntry]) -> [SynergyGroup] {
        Synergy.groups(Synergy.picks(suggestions, cards: cards, deck: deck, collection: collection))
    }

    /// Stáhne, co pro současné karty balíčku chybí, a přepočítá návrhy. Volá se při otevření
    /// a po každé změně karet (`.task(id:)` zruší předchozí běh, stažené stránky zůstanou).
    func refresh(_ deck: Deck) async {
        guard !preview else { return }
        let sources = Synergy.sources(deck)
        let missing = sources.filter { pages[synergyKey($0)] == nil && !unknownPages.contains(synergyKey($0)) }
        var networkFailed = false
        for (index, source) in missing.enumerated() {
            phase = .loading(done: index, total: missing.count)
            do {
                if let page = try await EdhrecClient.shared.cardPage(name: source) {
                    pages[synergyKey(source)] = page
                } else {
                    unknownPages.insert(synergyKey(source))
                }
            } catch {
                if Task.isCancelled { return }
                networkFailed = true
                break
            }
            if Task.isCancelled { return }
        }
        let found = sources.compactMap { source in pages[synergyKey(source)].map { (source: source, page: $0) } }
        var fresh = Synergy.suggestions(pages: found, deck: deck)
        phase = .loading(done: 0, total: 0)
        do {
            try await lookUp(Array(fresh.prefix(Synergy.maxSuggestions + 30)))
            if Task.isCancelled { return }
            let picks = Synergy.picks(fresh, cards: cards, deck: deck, collection: [])
            if picks.count < Self.fallbackBelow, let fallback = Synergy.fallback(deck) {
                let extra = Synergy.fallbackSuggestions(try await fallbackCards(fallback), fallback: fallback, deck: deck)
                let known = Set(fresh.map { synergyKey($0.name) })
                fresh += extra.filter { !known.contains(synergyKey($0.name)) }
            }
        } catch {
            if Task.isCancelled { return }
            networkFailed = true
        }
        suggestions = fresh
        phase = networkFailed && groups(deck, collection: []).isEmpty ? .failed : .loaded
    }

    /// Dohledá karty návrhů na Scryfallu (75 v jednom dotazu), jen ty, které ještě nezná.
    private func lookUp(_ suggestions: [SynergySuggestion]) async throws {
        let todo = suggestions.filter { cards[synergyKey($0.name)] == nil && !unknownCards.contains(synergyKey($0.name)) }
        guard !todo.isEmpty else { return }
        let names = Dictionary(todo.map { ($0.id, synergyKey($0.name)) }, uniquingKeysWith: { first, _ in first })
        let result = try await ScryfallClient.shared.collection(todo.map { .id($0.id) })
        for card in result.found { cards[synergyKey(card.name)] = card }
        for identifier in result.notFound {
            if case .id(let id) = identifier, let name = names[id] { unknownCards.insert(name) }
        }
    }

    private func fallbackCards(_ fallback: SynergyFallback) async throws -> [CardPrinting] {
        if let cached = fallbackResults[fallback.query] { return cached }
        let results = try await ScryfallClient.shared.search(fallback.query, unique: .cards)
        fallbackResults[fallback.query] = results
        for card in results where cards[synergyKey(card.name)] == nil { cards[synergyKey(card.name)] = card }
        return results
    }
}
