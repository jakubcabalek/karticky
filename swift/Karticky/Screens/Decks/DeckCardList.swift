import KartickyCore
import KartickyUI
import SwiftUI

/// Karty balíčku po částech: velitel, hlavní balíček po typech a sideboard. Ťuknutí kartu otevře,
/// podržení nabídne úpravy. Prázdný balíček nabídne, jak začít.
struct DeckCardList: View {
    let deck: Deck
    let layout: DeckCardLayout
    let open: (CardEntry, DeckBoard) -> Void
    let search: () -> Void
    let paste: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if deck.commander.isEmpty && deck.main.isEmpty && deck.sideboard.isEmpty {
            ContentUnavailableView {
                Label("Balíček je prázdný", systemImage: "rectangle.portrait.on.rectangle.portrait")
            } description: {
                Text(deck.deckFormat == .commander
                     ? "Začni velitelem: hledej legendární bytost a dej „Jako velitel“."
                     : "Přidej karty hledáním nebo vlož seznam karet.")
            } actions: {
                Button("Přidat kartu", action: search).buttonStyle(.gold)
                Button("Vložit seznam karet", action: paste)
            }
            .foregroundStyle(Color.kartickyLore)
        } else {
            if !deck.commander.isEmpty {
                section(deck.commander.count > 1 ? "Velitelé" : "Velitel", deck.commander, board: .commander)
            }
            ForEach(mainGroups, id: \.title) { group in
                section(group.title, group.items, board: .main)
            }
            if !deck.sideboard.isEmpty {
                section("Sideboard", deck.sideboard, board: .sideboard)
            }
        }
    }

    private func section(_ title: String, _ entries: [CardEntry], board: DeckBoard) -> some View {
        let count = entries.reduce(0) { $0 + $1.quantity }
        // Bez Lazy stacků: několik líných seznamů pod sebou uvnitř VStacku ve ScrollView odhaduje
        // výšku řádků, které ještě nevykreslil, a při posouvání se obsah přepočítal a hodil zpátky
        // nahoru (hlášeno testerem: „nenechá mě sjet k zemím“). Balíček má nejvýš ~100 karet,
        // obrázky se načítají až po zobrazení, takže obyčejný VStack/Grid stačí.
        return VStack(alignment: .leading, spacing: 0) {
            Ornament(verbatim: "\(title) · \(count)").padding(.vertical, 6)
            if layout == .images {
                // Řady po dvou (při velkém písmu po jedné) ze stejně širokých sloupců jako dřív
                // v LazyVGridu: `Grid` by sloupce měřil podle obsahu a druhý by přetekl displej.
                let columns = gridColumns
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(stride(from: 0, to: entries.count, by: columns)), id: \.self) { start in
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(entries[start..<min(start + columns, entries.count)]) { entry in
                                DeckCardTile(entry: entry, owned: owned(entry), isCommander: board == .commander)
                                    .modifier(actions(entry, board: board))
                                    .frame(maxWidth: .infinity, alignment: .top)
                            }
                            // Poslední neúplná řada: prázdné místo, ať karta nezabere celou šířku.
                            ForEach(0..<(start + columns - min(start + columns, entries.count)), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: layout == .art ? 8 : 0) {
                    ForEach(entries) { entry in
                        row(entry, board: board).modifier(actions(entry, board: board))
                        if layout == .list, entry.id != entries.last?.id {
                            Divider().overlay(Color.kartickyGoldLine.opacity(0.4))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: CardEntry, board: DeckBoard) -> some View {
        switch layout {
        case .art: DeckCardArtRow(entry: entry, owned: owned(entry), isCommander: board == .commander)
        case .text: DeckCardTextRow(entry: entry, owned: owned(entry), isCommander: board == .commander)
        case .list, .images: DeckCardRow(entry: entry, owned: owned(entry), isCommander: board == .commander)
        }
    }

    private func actions(_ entry: CardEntry, board: DeckBoard) -> DeckCardActions<some View> {
        DeckCardActions(open: { open(entry, board) }, menu: { menu(entry, board: board) })
    }

    /// Dva velké obrázky vedle sebe, při velkém písmu jeden; na iPadu dvakrát tolik.
    private var gridColumns: Int { (typeSize.isAccessibilitySize ? 1 : 2) * (sizeClass == .regular ? 2 : 1) }

    /// Fyzický balíček máš celý doma, nic v něm nechybí.
    private func owned(_ entry: CardEntry) -> Int {
        deck.kind == .physical ? entry.quantity : copiesOf(model.library.collection, entry.card)
    }

    @ViewBuilder
    private func menu(_ entry: CardEntry, board: DeckBoard) -> some View {
        if board != .commander {
            Button("Přidat kus", systemImage: "plus") {
                model.setDeckQuantity(entry.key, in: board, of: deck.id, to: entry.quantity + 1)
            }
            Button("Ubrat kus", systemImage: "minus") {
                model.setDeckQuantity(entry.key, in: board, of: deck.id, to: entry.quantity - 1)
            }
        }
        let canLead = entry.card.typeLine.contains("Legendary") || (entry.card.oracleText ?? "").contains("can be your commander")
        if board != .commander, canLead {
            Button("Udělat velitelem", systemImage: "crown") {
                model.moveDeckEntry(entry.key, from: board, to: .commander, of: deck.id)
            }
        }
        if board == .main {
            Button("Do sideboardu", systemImage: "arrow.turn.down.right") {
                model.moveDeckEntry(entry.key, from: .main, to: .sideboard, of: deck.id)
            }
        } else {
            Button("Do balíčku", systemImage: "arrow.turn.up.left") { model.moveDeckEntry(entry.key, from: board, to: .main, of: deck.id) }
        }
        if copiesOf(model.library.collection, entry.card) < entry.quantity {
            Button("Do Chci", systemImage: "star") { model.add(entry.card, to: .wishlist, quantity: entry.quantity) }
        }
        Divider()
        Button("Odebrat z balíčku", systemImage: "trash", role: .destructive) {
            model.setDeckQuantity(entry.key, in: board, of: deck.id, to: 0)
        }
    }

    /// Hlavní balíček po typech, uvnitř podle many a jména.
    private var mainGroups: [(title: String, items: [CardEntry])] {
        let sorted = deck.main.sorted { ($0.card.cmc ?? 0, $0.card.name) < ($1.card.cmc ?? 0, $1.card.name) }
        return groupedByCardType(sorted, typeLine: \.card.typeLine)
    }
}
