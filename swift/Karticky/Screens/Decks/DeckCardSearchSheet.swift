import KartickyCore
import KartickyUI
import SwiftUI

/// Přidání karet do balíčku: hledání v celém Scryfallu (jedna karta = jeden výsledek, řazeno
/// podle oblíbenosti v Commanderu). U Commanderu s velitelem jen karty v jeho barvách (vypínatelné).
/// Před hledáním návrhy „Hodí se k balíčku“ (`DeckSuggestions.swift`).
/// Přepínač „Moje sbírka“ hledá jen v kartách, které máš. „+“ dá kartu do balíčku, podržení nabídne velitele a sideboard.
struct DeckCardSearchSheet: View {
    let deckId: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [CardPrinting] = []
    @State private var state = SearchState.idle
    @State private var onlyIdentity = true
    @State private var added = 0
    @State private var source = Source.scryfall
    @State private var suggestions = DeckSuggestionsModel()

    /// Kde hledat: celý Scryfall, nebo jen karty, které už máš ve sbírce (stavba z toho, co máš).
    enum Source: Hashable {
        case scryfall, collection
    }

    enum SearchState: Equatable {
        case idle, searching, done, failed(String)
    }

    var body: some View {
        NavigationStack {
            List {
                ScreenHeader("Přidat kartu", compact: true)
                    .kartickyHeaderRow()
                KartickySegmented(selection: $source, options: [(.scryfall, "Všechny karty"), (.collection, "Moje sbírka")])
                    .accessibilityLabel("Hledat v")
                .listRowBackground(Color.clear)
                if let deck = model.deck(deckId), deck.deckFormat == .commander, !deck.commander.isEmpty {
                    Toggle(isOn: $onlyIdentity) {
                        Text("Jen v barvách velitele")
                    }
                    .tint(.kartickyAccent)
                    .listRowBackground(Color.clear)
                }
                content
            }
            .listStyle(.plain)
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Přidat kartu")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Jméno, typ nebo text karty"))
            .scrollDismissesKeyboard(.interactively)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .task(id: SearchKey(query: query, onlyIdentity: onlyIdentity, source: source)) { await search() }
            .sensoryFeedback(.success, trigger: added)
            .deckSuggestions(suggestions, deckId: deckId)
        }
    }

    @ViewBuilder private var content: some View {
        if source == .collection {
            let cards = collectionMatches
            if cards.isEmpty {
                ContentUnavailableView(
                    model.library.collection.isEmpty ? "Sbírka je prázdná" : "Ve sbírce nic takového",
                    systemImage: "square.grid.2x2",
                    description: Text("Hledáme podle jména (i v jazyce karty) a typu. Karty mimo barvy velitele schováváme.")
                )
                .foregroundStyle(Color.kartickyLore)
                .listRowBackground(Color.clear)
            } else {
                ForEach(cards, id: \.id) { card in
                    row(card).listRowBackground(Color.clear)
                }
            }
        } else {
            scryfallContent
        }
    }

    /// Karty ze sbírky podle dotazu (prázdný = všechny), každá jednou, u velitele jen v jeho barvách,
    /// nejdřív ty, které v balíčku ještě nejsou.
    private var collectionMatches: [CardPrinting] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let deck = model.deck(deckId)
        let identity: Set<String>? = {
            guard let deck, deck.deckFormat == .commander, onlyIdentity, !deck.commander.isEmpty else { return nil }
            return Set(deck.commander.flatMap(\.card.colorIdentity))
        }()
        let inDeck = Set(deck.map { deckEntries($0).map(\.card.identity) } ?? [])
        var seen = Set<String>()
        let cards = model.library.collection.map(\.card).filter { card in
            guard seen.insert(card.identity).inserted else { return false }
            if let identity, !Set(card.colorIdentity).isSubset(of: identity) { return false }
            guard !text.isEmpty else { return true }
            return card.name.localizedStandardContains(text)
                || (card.printedName?.localizedStandardContains(text) ?? false)
                || card.typeLine.localizedStandardContains(text)
        }
        return cards.sorted { lhs, rhs in
            let left = inDeck.contains(lhs.identity), right = inDeck.contains(rhs.identity)
            return left != right ? !left : (lhs.printedName ?? lhs.name) < (rhs.printedName ?? rhs.name)
        }
    }

    @ViewBuilder private var scryfallContent: some View {
        switch state {
        case .idle:
            // Než začneš psát: „Hodí se k balíčku“ podle karet, které v balíčku už jsou.
            DeckSuggestionsContent(deckId: deckId, suggestions: suggestions, compact: true) {
                ContentUnavailableView(
                    "Hledej ve všech kartách", systemImage: "sparkle.magnifyingglass",
                    description: Text("Napiš jméno karty anglicky, nebo hledání Scryfallu: „t:dragon“, „o:draw“, „cmc<=2“.")
                )
                .foregroundStyle(Color.kartickyLore)
                .listRowBackground(Color.clear)
            }
        case .searching where results.isEmpty:
            ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
        case .failed(let message):
            ContentUnavailableView("Hledání se nepovedlo", systemImage: "wifi.exclamationmark", description: Text(message))
                .listRowBackground(Color.clear)
        case .done where results.isEmpty:
            ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
        default:
            ForEach(results, id: \.id) { card in
                row(card).listRowBackground(Color.clear)
            }
            Text("Data o kartách: Scryfall")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
        }
    }

    private func row(_ card: CardPrinting) -> some View {
        let entry = CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil)
        let summary = CardSummary(entry: entry)
        let deck = model.deck(deckId)
        let inDeck = deck.map { copiesInDeck($0, card) } ?? 0
        // Plný limit kusů (Commander 1, jinak 4): další kus by balíček udělal nelegálním.
        let full = deck.flatMap { deckCopyLimit($0.deckFormat, card) }.map { inDeck >= $0 } ?? false
        let owned = copiesOf(model.library.collection, card)
        return HStack(spacing: 12) {
            ZoomableCardImage(card: card, width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(summary.name).font(.body.weight(.semibold)).lineLimit(2)
                Text(verbatim: card.typeLine).font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
                HStack(spacing: 8) {
                    PriceText(summary.price, showsChange: false).font(.caption)
                    if owned > 0 {
                        Text("máš \(owned)×").font(.caption2.weight(.bold)).foregroundStyle(Color.kartickyPositive)
                    }
                    if inDeck > 0 {
                        Text("v balíčku \(inDeck)×").font(.caption2.weight(.bold)).foregroundStyle(Color.kartickyAccent)
                    }
                }
            }
            Spacer(minLength: 8)
            Menu {
                Button("Do balíčku", systemImage: "plus") { add(card, to: .main) }
                if isCommanderCandidate(card) {
                    Button("Jako velitel", systemImage: "crown") { add(card, to: .commander) }
                }
                Button("Do sideboardu", systemImage: "arrow.turn.down.right") { add(card, to: .sideboard) }
                Button("Do Chci", systemImage: "star") { model.add(card, to: .wishlist) }
            } label: {
                Image(systemName: full ? "checkmark" : "plus")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 40, height: 40)
            } primaryAction: {
                add(card, to: needsCommander && isCommanderCandidate(card) ? .commander : .main)
            }
            .buttonStyle(GoldButtonStyle(cornerRadius: 20, horizontalPadding: 0))
            .disabled(full)
            .accessibilityLabel(full ? Text("\(summary.name) už je v balíčku") : Text("Přidat \(summary.name)"))
            .accessibilityHint("Podržením vybereš velitele nebo sideboard")
        }
        .padding(.vertical, 4)
    }

    private var needsCommander: Bool {
        guard let deck = model.deck(deckId) else { return false }
        return deck.deckFormat == .commander && deck.commander.isEmpty
    }

    private func isCommanderCandidate(_ card: CardPrinting) -> Bool {
        let front = card.typeLine.components(separatedBy: " // ")[0]
        return (front.contains("Legendary") && front.contains("Creature"))
            || (card.oracleText ?? "").localizedCaseInsensitiveContains("can be your commander")
            || front.contains("Background")
    }

    private func add(_ card: CardPrinting, to board: DeckBoard) {
        model.addToDeck(card, deckId: deckId, board: board)
        added += 1
    }

    /// Dotaz pro Scryfall: u balíčku s velitelem omezení na jeho barvy (`id<=wubg`),
    /// u prázdného Commanderu nabídne nejdřív možné velitele.
    private var scryfallQuery: String {
        var text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let deck = model.deck(deckId) else { return text }
        let format = deck.deckFormat
        if format != .casual { text += " legal:\(format.rawValue)" }
        if format == .commander, onlyIdentity, !deck.commander.isEmpty {
            let identity = Set(deck.commander.flatMap(\.card.colorIdentity))
            text += " id<=\(identity.isEmpty ? "c" : identity.sorted().joined().lowercased())"
        }
        return text
    }

    private func search() async {
        guard source == .scryfall else { return }
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            results = []
            state = .idle
            return
        }
        // Počkat, až se dopíše (Scryfall nechce dotaz na každé písmeno).
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        state = .searching
        do {
            let found = try await ScryfallClient.shared.search(scryfallQuery, unique: .cards)
            guard !Task.isCancelled else { return }
            results = found
            state = .done
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
        }
    }
}

private struct SearchKey: Equatable {
    let query: String
    let onlyIdentity: Bool
    let source: DeckCardSearchSheet.Source
}
