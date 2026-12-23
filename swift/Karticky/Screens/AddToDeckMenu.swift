import KartickyCore
import KartickyUI
import SwiftUI

/// Balíčky, do kterých jde karta přidat, a „Nový balíček s kartou“. Obsah nabídky pro detail karty,
/// Hledat i podržení karty ve Sbírce. Balíček s plným počtem kusů je zašedlý.
struct AddToDeckItems: View {
    let card: CardPrinting
    var finish: Finish = .nonfoil
    var onAdded: () -> Void = {}
    @Environment(AppModel.self) private var model
    @Environment(\.appLinks) private var links

    var body: some View {
        ForEach(model.library.decks) { deck in
            let full = deckIsFull(deck, for: card)
            Button {
                model.addToDeck(card, deckId: deck.id, board: defaultBoard(deck, for: card), finish: finish)
                onAdded()
            } label: {
                if full {
                    Label(deck.name, systemImage: "checkmark")
                } else {
                    Text(verbatim: deck.name)
                }
            }
            .disabled(full)
        }
        Divider()
        Button("Nový balíček s kartou", systemImage: "plus") {
            let id = model.createDeck(named: canBeCommander(card) ? card.name : "")
            if let deck = model.deck(id) {
                model.addToDeck(card, deckId: id, board: defaultBoard(deck, for: card), finish: finish)
            }
            onAdded()
            links.openDeck(id)
        }
    }
}

/// Tlačítko „Do balíčku“ v detailu karty.
struct AddToDeckButton: View {
    let card: CardPrinting
    var finish: Finish = .nonfoil
    @State private var added = 0

    var body: some View {
        Menu {
            AddToDeckItems(card: card, finish: finish) { added += 1 }
        } label: {
            Label("Do balíčku", systemImage: "rectangle.portrait.on.rectangle.portrait")
                .font(.body.weight(.bold))
                .foregroundStyle(Color.kartickyAccent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.kartickyChip))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.kartickyGoldLine))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Vybereš balíček, do kterého se karta přidá")
        .sensoryFeedback(.success, trigger: added)
    }
}
