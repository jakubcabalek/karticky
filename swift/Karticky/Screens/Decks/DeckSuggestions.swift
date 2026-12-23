import KartickyCore
import KartickyUI
import SwiftUI

/// „Hodí se k balíčku“ jako obsah seznamu: návrhy podle karet v balíčku, po typech, v každé skupině
/// nejdřív karty ze sbírky, u každé „protože máš X, Y“. „+“ dá kartu do balíčku (výtisk ze sbírky,
/// když ho máš), podržení nabídne Chci. Používá ho přidávání karet (než začneš psát) i sheet Návrhy.
/// Stahování spouští `.deckSuggestions(_:deckId:)` na rodiči.
struct DeckSuggestionsContent<Placeholder: View>: View {
    let deckId: String
    let suggestions: DeckSuggestionsModel
    /// V přidávání karet: nadpis sekce a bez úvodního textu.
    var compact = false
    @ViewBuilder var placeholder: () -> Placeholder
    @Environment(AppModel.self) private var model

    var body: some View {
        if let deck = model.deck(deckId) {
            let groups = suggestions.groups(deck, collection: model.library.collection)
            if groups.isEmpty {
                empty
            } else {
                if compact {
                    Section {
                        status.listRowBackground(Color.clear)
                    } header: {
                        Text("Hodí se k balíčku").font(.headline).foregroundStyle(Color.kartickyHeading).textCase(nil)
                    }
                } else if case .loading = suggestions.phase {
                    Section { status.listRowBackground(Color.clear) }
                }
                ForEach(groups) { group in
                    Section {
                        ForEach(group.picks) { pick in
                            DeckSuggestionRow(deckId: deckId, pick: pick).listRowBackground(Color.clear)
                        }
                    } header: {
                        Ornament(verbatim: "\(group.title) · \(group.picks.count)")
                    }
                }
                Section {
                    Text("Návrhy: EDHREC · Data o kartách: Scryfall")
                        .font(.footnote).foregroundStyle(Color.kartickyMuted)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
    }

    /// Řádek nad návrhy: co se děje (stahování) nebo odkud návrhy jsou.
    @ViewBuilder private var status: some View {
        switch suggestions.phase {
        case .loading(let done, let total) where total > 0:
            Label {
                Text("Hledám další návrhy… \(done)/\(total)")
            } icon: {
                ProgressView()
            }
            .font(.footnote).foregroundStyle(Color.kartickyLore)
        case .loading:
            Label { Text("Hledám další návrhy…") } icon: { ProgressView() }
                .font(.footnote).foregroundStyle(Color.kartickyLore)
        default:
            Text("Podle karet, které v balíčku už máš. Nahoře karty ze sbírky.")
                .font(.footnote).foregroundStyle(Color.kartickyLore)
        }
    }

    @ViewBuilder private var empty: some View {
        switch suggestions.phase {
        case .idle, .loading:
            HStack(spacing: 10) {
                ProgressView()
                if case .loading(let done, let total) = suggestions.phase, total > 0 {
                    Text("Hledám karty, které se hodí… \(done)/\(total)")
                } else {
                    Text("Hledám karty, které se hodí…")
                }
            }
            .font(.footnote).foregroundStyle(Color.kartickyLore)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .listRowBackground(Color.clear)
        case .failed:
            VStack(spacing: 8) {
                Text("Návrhy se nepodařilo stáhnout. Zkontroluj internet.")
                    .font(.footnote).foregroundStyle(Color.kartickyLore).multilineTextAlignment(.center)
                placeholder()
            }
            .listRowBackground(Color.clear)
        case .loaded:
            placeholder()
        }
    }
}

/// Řádek návrhu: obrázek (ťuknutím zvětšit), jméno, důvod, cena, Máš / V Chci, „+“.
private struct DeckSuggestionRow: View {
    let deckId: String
    let pick: SynergyPick
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var added = 0
    @State private var zooming = false

    var body: some View {
        let owned = model.library.collection.first { synergyKey($0.card.name) == synergyKey(pick.card.name) }?.card
        let wished = ownsCard(named: pick.card.name, in: model.library.wishlist)
        let summary = CardSummary(
            entry: CardEntry(key: pick.card.id, card: owned ?? pick.card, quantity: 1, finish: .nonfoil, addedAt: nil)
        )
        HStack(spacing: 12) {
            Button { zooming = true } label: {
                CardImage(summary).frame(width: typeSize.isAccessibilitySize ? 56 : 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Zvětšit \(summary.name)"))
            VStack(alignment: .leading, spacing: 3) {
                Text(summary.name).font(.body.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                if !pick.suggestion.reasons.isEmpty {
                    Text("protože máš \(reasons(pick.suggestion.reasons))")
                        .font(.caption).foregroundStyle(Color.kartickyLore)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                }
                HStack(spacing: 8) {
                    PriceText(summary.price, showsChange: false)
                    if owned != nil {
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
            Menu {
                Button("Do balíčku", systemImage: "plus") { add(owned ?? pick.card) }
                if owned == nil && !wished {
                    Button("Do Chci", systemImage: "star") {
                        model.add(pick.card, to: .wishlist)
                        added += 1
                    }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 40, height: 40)
            } primaryAction: {
                add(owned ?? pick.card)
            }
            .buttonStyle(GoldButtonStyle(cornerRadius: 20, horizontalPadding: 0))
            .accessibilityLabel(Text("Přidat \(summary.name) do balíčku"))
            .accessibilityHint("Podržením přidáš do Chci")
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.success, trigger: added)
        .fullScreenCover(isPresented: $zooming) {
            let card = owned ?? pick.card
            LoadingCardZoomView(id: card.id, name: card.name, imageURL: card.imageNormal, known: card)
        }
    }

    /// „X“, „X a Y“, „X, Y a další 2“.
    private func reasons(_ names: [String]) -> String {
        switch names.count {
        case 1: names[0]
        case 2: String(localized: "\(names[0]) a \(names[1])")
        default: String(localized: "\(names[0]), \(names[1]) a další \(names.count - 2)")
        }
    }

    private func add(_ card: CardPrinting) {
        model.addToDeck(card, deckId: deckId)
        added += 1
    }
}

extension View {
    /// Stáhne návrhy „Hodí se k balíčku“ a obnoví je po každé změně karet balíčku.
    func deckSuggestions(_ suggestions: DeckSuggestionsModel, deckId: String) -> some View {
        modifier(DeckSuggestionsRefresh(suggestions: suggestions, deckId: deckId))
    }
}

private struct DeckSuggestionsRefresh: ViewModifier {
    let suggestions: DeckSuggestionsModel
    let deckId: String
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let deck = model.deck(deckId)
        content.task(id: deck.map { Synergy.sources($0) + [$0.format] + $0.commander.map(\.card.name) }) {
            guard let deck else { return }
            await suggestions.refresh(deck)
        }
    }
}

/// Sheet „Hodí se k balíčku“ z detailu balíčku (Návrhy).
struct DeckSuggestionsSheet: View {
    let deckId: String
    @State var suggestions = DeckSuggestionsModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ScreenHeader("Hodí se k balíčku", lore: "Karty k tomu, co v balíčku už máš", compact: true)
                    .kartickyHeaderRow(plain: true)
                DeckSuggestionsContent(deckId: deckId, suggestions: suggestions) {
                    ContentUnavailableView(
                        "Zatím není z čeho vybírat", systemImage: "sparkles",
                        description: Text("Přidej do balíčku pár karet a navrhnu další, které se k nim hodí.")
                    )
                    .foregroundStyle(Color.kartickyLore)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Hodí se k balíčku")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .deckSuggestions(suggestions, deckId: deckId)
        }
    }
}

#if DEBUG
extension DeckSuggestionsModel {
    /// Návrhy k ukázkovému balíčku Atraxa (bez sítě): Cyclonic Rift je v Chci, ostatní ne,
    /// Dockside je mimo barvy velitele a neukáže se.
    static var sample: DeckSuggestionsModel {
        func card(_ name: String, _ type: String, _ identity: [String], _ eur: Double) -> CardPrinting {
            CardPrinting(json: [
                "id": .string(Edhrec.slug(name)), "name": .string(name), "typeLine": .string(type),
                "colorIdentity": .array(identity.map(JSONValue.string)), "prices": .object(["eur": .number(eur)]),
                "legalities": .object(["commander": .string("legal")])
            ])
        }
        let library = Library.sample
        let names = ["Cyclonic Rift", "Dockside Extortionist"]
        let owned = (library.collection + library.wishlist).map(\.card).filter { names.contains($0.name) }
        let cards = owned + [
            card("Doubling Season", "Enchantment", ["G"], 42.5),
            card("Evolution Sage", "Creature — Elf Druid", ["G"], 0.4),
            card("Deepglow Skate", "Creature — Fish", ["U"], 6.2),
            card("Teferi's Protection", "Instant", ["W"], 24.9)
        ]
        func suggestion(_ name: String, _ score: Double, _ reasons: [String]) -> SynergySuggestion {
            SynergySuggestion(id: Edhrec.slug(name), name: name, score: score, reasons: reasons)
        }
        return DeckSuggestionsModel(suggestions: [
            suggestion("Doubling Season", 3.1, ["Atraxa, Praetors' Voice", "Smothering Tithe"]),
            suggestion("Evolution Sage", 2.4, ["Atraxa, Praetors' Voice"]),
            suggestion("Dockside Extortionist", 2.2, ["Smothering Tithe"]),
            suggestion("Cyclonic Rift", 2.0, ["Counterspell", "Rhystic Study", "Fierce Guardianship", "Fact or Fiction"]),
            suggestion("Teferi's Protection", 1.8, ["Smothering Tithe", "Swords to Plowshares", "Rhystic Study"]),
            suggestion("Deepglow Skate", 1.5, ["Atraxa, Praetors' Voice"])
        ], cards: cards)
    }
}

#Preview("Hodí se k balíčku") {
    DeckSuggestionsSheet(deckId: "atraxa", suggestions: .sample).environment(AppModel.preview())
}
#endif
