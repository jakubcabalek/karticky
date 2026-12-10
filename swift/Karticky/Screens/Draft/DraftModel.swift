import Foundation
import KartickyCore
import KartickyUI
import Observation

/// Draft simulátor: výběr edice, draft s boty (KartickyCore `Draft`) a stavba balíčku na 40 karet.
/// Karty edice se stahují ze Scryfallu (seřazené podle EDHREC, z toho boti poznají oblíbené karty).
@MainActor @Observable
final class DraftModel {
    enum Phase: Equatable {
        case sets, loading(String), picking, building, failed(String)
    }

    /// Jak získat edice a karty. V aplikaci Scryfall, v náhledech a snapshotech pevná data.
    struct Source: Sendable {
        var sets: @Sendable () async throws -> [DraftableSet]
        var pool: @Sendable (DraftableSet) async throws -> DraftPool
    }

    private(set) var phase: Phase = .sets
    private(set) var sets: [DraftableSet] = []
    private(set) var setsFailed = false
    private(set) var draft: Draft?
    /// Balíček, který si stavíš po draftu.
    var deck = DraftDeck()
    /// Počet výběrů (pro haptiku).
    private(set) var pickCount = 0
    /// Síla balíčků botů, spočítaná jednou po draftu (pořadí u stolu).
    private(set) var rivals: [Int] = []

    @ObservationIgnored private let source: Source

    init(source: Source = .scryfall, sets: [DraftableSet] = [], draft: Draft? = nil) {
        self.source = source
        self.sets = sets
        if let draft {
            self.draft = draft
            phase = draft.isFinished ? .building : .picking
            if draft.isFinished {
                deck = suggestDeck(draft.myPicks, pool: draft.pool)
                rivals = draft.rivalPowers
            }
        }
    }

    func loadSets() async {
        guard sets.isEmpty else { return }
        setsFailed = false
        do {
            sets = try await source.sets()
        } catch {
            setsFailed = true
        }
    }

    func start(_ set: DraftableSet) async {
        phase = .loading(set.name)
        do {
            let pool = try await source.pool(set)
            guard pool.canDraft else {
                phase = .failed(String(localized: "Edice \(set.name) nemá dost karet na boostery. Zkus jinou."))
                return
            }
            var generator = SystemRandomNumberGenerator()
            draft = Draft(pool: pool, using: &generator)
            deck = DraftDeck()
            pickCount = 0
            phase = .picking
        } catch {
            phase = .failed(String(localized: "Karty se nepodařilo stáhnout ze Scryfallu. Zkontroluj připojení a zkus to znovu."))
        }
    }

    func take(_ cardId: Int) {
        guard var current = draft else { return }
        guard current.take(cardId) else { return }
        draft = current
        pickCount += 1
        if current.isFinished {
            deck = suggestDeck(current.myPicks, pool: current.pool)
            rivals = current.rivalPowers
            phase = .building
        }
    }

    /// Zpátky na výběr edice (zahodí rozdraftované karty).
    func restart() {
        draft = nil
        deck = DraftDeck()
        phase = .sets
    }

    // MARK: - Stavba balíčku

    func suggest() {
        guard let draft else { return }
        deck = suggestDeck(draft.myPicks, pool: draft.pool)
    }

    func toggle(_ cardId: Int) {
        if deck.main.contains(cardId) {
            deck.main.remove(cardId)
        } else {
            deck.main.insert(cardId)
        }
    }

    func setLands(_ color: String, to count: Int) {
        deck.lands[color] = max(0, min(count, 30))
    }

    var mainCards: [DraftCard] { sorted(draft?.myPicks.filter { deck.main.contains($0.id) } ?? []) }
    var sideboardCards: [DraftCard] { sorted(draft?.myPicks.filter { !deck.main.contains($0.id) } ?? []) }
    var deckSize: Int { deck.main.count + deck.landCount }

    /// Známka a rozbor balíčku, jak ho máš teď postavený.
    var grade: DraftGrade? {
        guard let draft else { return nil }
        return gradeDeck(mainCards.map(\.card), landCount: deck.landCount, pool: draft.pool, rivals: rivals)
    }
    var deckColors: [String] {
        let colors = Set(mainCards.flatMap(\.card.colors))
        return manaOrder.filter { colors.contains($0) }
    }

    /// Řazení jako v balíčku: podle many, pak podle jména.
    private func sorted(_ cards: [DraftCard]) -> [DraftCard] {
        cards.sorted { lhs, rhs in
            let left = lhs.card.cmc ?? 0
            let right = rhs.card.cmc ?? 0
            return left == right ? lhs.card.name < rhs.card.name : left < right
        }
    }

    /// Uloží balíček do Balíčků (online návrh, bez pravidel): hlavní balíček + základní země,
    /// zbytek draftu jako sideboard. Vrátí id balíčku.
    @discardableResult
    func save(to app: AppModel) -> String? {
        guard let draft else { return nil }
        let now = app.now
        var main: [CardEntry] = []
        var sideboard: [CardEntry] = []
        for card in mainCards { main = addCard(main, card.card, now: now) }
        for color in manaOrder {
            if let land = draft.pool.basics[color], let count = deck.lands[color], count > 0 {
                main = addCard(main, land, quantity: count, now: now)
            }
        }
        for card in sideboardCards { sideboard = addCard(sideboard, card.card, now: now) }
        return app.createDeck(
            named: String(localized: "Draft · \(draft.pool.name)"), format: .casual, kind: .online,
            boards: [.main: main, .sideboard: sideboard]
        )
    }
}

extension DraftModel.Source {
    /// Edice a karty ze Scryfallu.
    static let scryfall = DraftModel.Source(
        sets: {
            let today = Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash).format(Date())
            return draftableSets(try await ScryfallClient.shared.setsJSON(), today: today)
        },
        pool: { set in
            let client = ScryfallClient.shared
            var cards = try await client.searchAll("e:\(set.code) is:booster")
            // Starší edice nemají u karet značku „booster“: vezme se celá edice.
            if cards.count < 60 { cards = try await client.searchAll("e:\(set.code) -t:basic") }
            var basics = try await client.searchAll("e:\(set.code) t:basic", unique: .prints, maxPages: 1)
            if Set(basics.map(\.name)).count < 5 {
                basics += try await client.searchAll(
                    "!\"Plains\" or !\"Island\" or !\"Swamp\" or !\"Mountain\" or !\"Forest\"", maxPages: 1
                )
            }
            return DraftPool(code: set.code, name: set.name, cards: cards, basics: basics)
        }
    )
}

#if DEBUG
extension DraftModel.Source {
    /// Náhledy a snapshoty: pevná edice z ukázkových karet, bez sítě.
    static let preview = DraftModel.Source(
        sets: { DraftModel.previewSets },
        pool: { _ in DraftModel.previewPool }
    )
}

extension DraftModel {
    nonisolated static let previewSets = [
        DraftableSet(code: "fdn", name: "Foundations", releasedAt: "2024-11-15", cardCount: 291),
        DraftableSet(code: "dsk", name: "Duskmourn: House of Horror", releasedAt: "2024-09-27", cardCount: 286),
        DraftableSet(code: "blb", name: "Bloomburrow", releasedAt: "2024-08-02", cardCount: 280)
    ]

    /// Edice z ukázkových karet: každá karta v několika kopiích s různou vzácností.
    nonisolated static var previewPool: DraftPool {
        let samples = CardSummary.samples + CardSummary.wishlistSamples
        var cards: [CardPrinting] = []
        let rarities = ["common", "common", "common", "uncommon", "uncommon", "rare", "mythic"]
        for index in 0..<120 {
            let sample = samples[index % samples.count]
            cards.append(CardPrinting(json: [
                "id": .string("\(sample.id)-\(index)"), "oracleId": .string("oracle-\(sample.id)-\(index)"),
                "name": .string(sample.name), "set": .string("fdn"), "rarity": .string(rarities[index % rarities.count]),
                "typeLine": .string(sample.typeLine), "manaCost": .string(sample.manaCost),
                "colors": .array(sample.colors.filter { $0 != .colorless }.map { .string($0.rawValue) }),
                "imageNormal": .string(sample.imageURL?.absoluteString ?? "")
            ]))
        }
        return DraftPool(code: "fdn", name: "Foundations", cards: cards)
    }

    /// Model uprostřed draftu (3 výběry za sebou) nebo po něm.
    static func preview(finished: Bool = false) -> DraftModel {
        var generator = PreviewRandom()
        var draft = Draft(pool: previewPool, using: &generator)
        let picks = finished ? 42 : 3
        for _ in 0..<picks where !draft.isFinished {
            draft.take(draft.currentPack[0].id, using: &generator)
        }
        return DraftModel(source: .preview, draft: draft)
    }
}

/// Opakovatelná náhoda pro náhledy (stejný booster pokaždé).
struct PreviewRandom: RandomNumberGenerator {
    var state: UInt64 = 42
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
#endif
