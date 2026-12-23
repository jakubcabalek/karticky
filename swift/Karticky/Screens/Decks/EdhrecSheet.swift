import KartickyCore
import KartickyUI
import SwiftUI

/// Doporučení k veliteli z EDHREC: skupiny jako na EDHREC (česky), v každé nejdřív karty, které máš,
/// bez karet, které už v balíčku jsou. Karta jde jedním ťuknutím do balíčku nebo do Chci,
/// ťuknutím na obrázek se zvětší přes celou obrazovku.
struct EdhrecSheet: View {
    let deckId: String
    /// Test a náhledy: stránka bez sítě.
    var preloaded: EdhrecPage?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var page: EdhrecPage?
    @State private var state = LoadState.loading
    @State private var adding: Set<String> = []
    @State private var added = 0
    @State private var failure: String?
    @State private var zoomed: EdhrecCard?

    private enum LoadState: Equatable {
        case loading, loaded, unknown, failed
    }

    var body: some View {
        NavigationStack {
            Group {
                if let deck = model.deck(deckId) {
                    content(deck)
                } else {
                    ContentUnavailableView("Balíček už není", systemImage: "rectangle.stack.badge.minus")
                }
            }
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Doporučení k veliteli")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: added)
            .alert("Kartu se nepodařilo přidat", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: failure ?? "")
            }
        }
        .task { await load() }
        .fullScreenCover(item: $zoomed) { card in
            LoadingCardZoomView(
                id: card.id, name: card.name, imageURL: card.imageURL,
                known: model.library.collection.first { $0.card.id == card.id }?.card
            )
        }
    }

    @ViewBuilder
    private func content(_ deck: Deck) -> some View {
        switch state {
        case .loading:
            ProgressView("Načítám z EDHREC…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unknown:
            ContentUnavailableView(
                "EDHREC velitele nezná", systemImage: "questionmark.circle",
                description: Text("Pro tohohle velitele zatím nejsou doporučení.")
            )
        case .failed:
            ContentUnavailableView {
                Label("Nejde se připojit", systemImage: "wifi.slash")
            } description: {
                Text("Doporučení se stahují z EDHREC. Zkontroluj internet.")
            } actions: {
                Button("Zkusit znovu") { Task { await load() } }.buttonStyle(.gold)
            }
        case .loaded:
            if let page {
                list(deck, page: page)
            }
        }
    }

    private func list(_ deck: Deck, page: EdhrecPage) -> some View {
        let sections = edhrecRecommendations(page, deck: deck, collection: model.library.collection)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    ScreenHeader(title: Text("Doporučení"), lore: Text(verbatim: page.commander), compact: true) {
                        EmptyView()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if let decks = page.decks {
                        Text("Podle \(decks.formatted()) balíčků na EDHREC. Nahoře v každé skupině karty, které máš.")
                            .font(.footnote).foregroundStyle(Color.kartickyLore)
                    }
                }
                .listRowBackground(Color.clear)
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.cards) { card in
                        row(card, deck: deck).listRowBackground(Color.clear)
                    }
                } header: {
                    Ornament(verbatim: "\(section.title) · \(section.cards.count)")
                }
            }
            Section {
                Text("Doporučení: EDHREC · Data o kartách: Scryfall")
                    .font(.footnote).foregroundStyle(Color.kartickyMuted)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
    }

    private func row(_ card: EdhrecCard, deck: Deck) -> some View {
        let owned = ownsCard(named: card.name, in: model.library.collection)
        let wished = ownsCard(named: card.name, in: model.library.wishlist)
        let busy = adding.contains(card.id)
        return HStack(spacing: 12) {
            Button { zoomed = card } label: {
                CardImage(url: card.imageURL, name: card.name).frame(width: typeSize.isAccessibilitySize ? 56 : 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Zvětšit \(card.name)"))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: card.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                HStack(spacing: 8) {
                    if let inclusion = card.inclusion {
                        Text("\(Int((inclusion * 100).rounded())) % balíčků")
                    }
                    if owned {
                        Label("Máš", systemImage: "checkmark.circle.fill").foregroundStyle(Color.kartickyPositive)
                    } else if wished {
                        Label("V Chci", systemImage: "star.fill").foregroundStyle(Color.kartickyAccent)
                    }
                }
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
            }
            .kartickySeparatorLeading()
            Spacer(minLength: 8)
            if busy {
                ProgressView()
            } else {
                Menu {
                    Button("Do balíčku", systemImage: "plus") { Task { await add(card, deck: deck, toWishlist: false) } }
                    if !owned && !wished {
                        Button("Do Chci", systemImage: "star") { Task { await add(card, deck: deck, toWishlist: true) } }
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.kartickyAccent)
                }
                .accessibilityLabel(Text("Přidat \(card.name)"))
            }
        }
        .padding(.vertical, 6)
    }

    private func load() async {
        if let preloaded {
            page = preloaded
            state = .loaded
            return
        }
        guard let deck = model.deck(deckId) else { return }
        state = .loading
        do {
            page = try await EdhrecClient.shared.page(commanders: deck.commander.map(\.card.name))
            state = page == nil ? .unknown : .loaded
        } catch {
            state = .failed
        }
    }

    /// Do balíčku jde výtisk ze sbírky, když ho mám; jinak ten, který doporučuje EDHREC (ze Scryfallu).
    private func add(_ recommended: EdhrecCard, deck: Deck, toWishlist: Bool) async {
        adding.insert(recommended.id)
        defer { adding.remove(recommended.id) }
        let mine = model.library.collection.first { ownsCard(named: recommended.name, in: [$0]) }?.card
        let card: CardPrinting
        if let mine, !toWishlist {
            card = mine
        } else {
            do {
                guard let fetched = try await ScryfallClient.shared.card(id: recommended.id) else {
                    failure = String(localized: "Scryfall kartu nenašel.")
                    return
                }
                card = fetched
            } catch {
                failure = String(localized: "Nejde se připojit. Zkontroluj internet.")
                return
            }
        }
        if toWishlist {
            model.add(card, to: .wishlist)
        } else {
            model.addToDeck(card, deckId: deck.id)
        }
        added += 1
    }
}

#if DEBUG
extension EdhrecPage {
    /// Ukázková stránka pro náhledy a snapshoty (bez sítě a obrázků).
    static var sample: EdhrecPage {
        func card(_ id: String, _ name: String, _ decks: Int) -> EdhrecCard {
            EdhrecCard(id: id, name: name, synergy: 0.2, decks: decks, potentialDecks: 47_107)
        }
        return EdhrecPage(commander: "Atraxa, Praetors' Voice", decks: 47_107, sections: [
            EdhrecSection(tag: "topcards", title: "Nejhranější", cards: [
                card("sol-ring", "Sol Ring", 45_000), card("doubling-season", "Doubling Season", 21_300),
                card("counterspell", "Counterspell", 12_900)
            ]),
            EdhrecSection(tag: "creatures", title: "Bytosti", cards: [
                card("evolution-sage", "Evolution Sage", 18_200), card("lightning-bolt", "Lightning Bolt", 900)
            ])
        ])
    }
}

#Preview("Doporučení z EDHREC") {
    EdhrecSheet(deckId: "atraxa", preloaded: .sample).environment(AppModel.preview())
}
#endif
