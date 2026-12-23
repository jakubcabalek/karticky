import KartickyCore
import KartickyUI
import SwiftUI

/// Rozbor balíčku: kolik zemí (a kolik se doporučuje), šance na 2–4 země v první ruce
/// a bilance barev (symboly many v kouzlech proti zemím, které barvu dávají).
struct DeckAnalysisPanel: View {
    let deck: Deck

    var body: some View {
        let lands = landCount(deck)
        let library = deck.main.reduce(0) { $0 + $1.quantity }
        let landsInLibrary = deck.main.filter { $0.card.typeLine.components(separatedBy: " // ")[0].contains("Land") }
            .reduce(0) { $0 + $1.quantity }
        let recommended = recommendedLands(deck.deckFormat)
        let odds = drawProbability(deckSize: library, successes: landsInLibrary, in: 2...4)
        let balance = colorBalance(deck)
        let totalPips = max(1, balance.reduce(0) { $0 + $1.pips })
        let totalSources = max(1, balance.reduce(0) { $0 + $1.sources })

        VStack(alignment: .leading, spacing: 12) {
            Text("Rozbor")
                .font(.cinzel(17, relativeTo: .headline))
                .foregroundStyle(Color.kartickyHeading)
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text("Země: \(lands)")
                } icon: {
                    Image(systemName: recommended.contains(lands) ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(recommended.contains(lands) ? Color.kartickyPositive : Color.kartickyWarning)
                }
                Spacer()
                Text("obvykle \(recommended.lowerBound)–\(recommended.upperBound)")
                    .foregroundStyle(Color.kartickyMuted)
            }
            .font(.subheadline.weight(.semibold))
            if library >= 7 {
                HStack(alignment: .firstTextBaseline) {
                    Text("2–4 země v první ruce")
                    Spacer()
                    Text(odds, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(odds >= 0.7 ? Color.kartickyPositive : Color.kartickyWarning)
                }
                .font(.subheadline.weight(.semibold))
                landDrops
            }
            if !balance.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Barva")
                        Spacer()
                        Text("symboly · země")
                    }
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.kartickyMuted)
                    ForEach(balance, id: \.color) { item in
                        row(
                            item, pipShare: Double(item.pips) / Double(totalPips),
                            sourceShare: Double(item.sources) / Double(totalSources)
                        )
                    }
                }
            }
        }
        .padding(16)
        .gildedPanel()
    }

    /// Zem na každý tah do 3. a 4. tahu. Ve hře dvou hráčů zvlášť, když začínáš a když jsi druhý
    /// (začínající v prvním tahu nelíže); v Commanderu líže každý, tak stačí jedno číslo.
    private var landDrops: some View {
        let twoPlayer = !drawsOnFirstTurn(deck.deckFormat)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach([3, 4], id: \.self) { turn in
                HStack(alignment: .firstTextBaseline) {
                    Text("\(turn) země do \(turn). tahu")
                    Spacer()
                    if twoPlayer {
                        percent(landDropOdds(deck: deck, turn: turn, onThePlay: true))
                        Text(verbatim: "/").foregroundStyle(Color.kartickyMuted)
                    }
                    percent(landDropOdds(deck: deck, turn: turn, onThePlay: false))
                }
            }
            if twoPlayer {
                Text("Když začínáš / když jsi druhý (začínající v prvním tahu nelíže).")
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
            }
        }
        .font(.subheadline)
    }

    private func percent(_ value: Double) -> some View {
        Text(value, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit()
            .foregroundStyle(Color.kartickyPrice)
    }

    private func row(_ item: ColorBalance, pipShare: Double, sourceShare: Double) -> some View {
        let color = ManaColor(rawValue: item.color) ?? .colorless
        // Země by měly barvu dávat aspoň zhruba v poměru, v jakém ji chtějí kouzla.
        let short = item.pips > 0 && sourceShare + 0.1 < pipShare
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                ManaDots(colors: [color], size: 14)
                Text(verbatim: color.czechName.capitalized)
                Spacer()
                Text(verbatim: "\(item.pips) · \(item.sources)")
                    .monospacedDigit()
                    .foregroundStyle(short ? Color.kartickyWarning : Color.kartickyMuted)
            }
            .font(.subheadline)
            GeometryReader { proxy in
                VStack(alignment: .leading, spacing: 2) {
                    Capsule().fill(color.color).frame(width: max(2, proxy.size.width * pipShare), height: 4)
                    Capsule().fill(color.color.opacity(0.45)).frame(width: max(2, proxy.size.width * sourceShare), height: 4)
                }
            }
            .frame(height: 10)
            .accessibilityHidden(true)
            if short {
                Text("Málo zemí, které dávají tuhle barvu.")
                    .font(.caption)
                    .foregroundStyle(Color.kartickyWarning)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(color.czechName): \(item.pips) symbolů many, \(item.sources) zemí"))
    }
}

/// Karta z balíčku zblízka: obrázek, typ, mana, text, cena a kolik jich máš.
/// S `deckId` jde změnit edici (tisk) karty v balíčku.
struct DeckCardDetailSheet: View {
    let entry: CardEntry
    var deckId: String?
    var board: DeckBoard = .main
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var wished = 0
    @State private var showsPrintings = false
    @Environment(\.appLinks) private var links

    /// Karta tak, jak je v balíčku teď (počet se tady dá měnit).
    private var inDeck: CardEntry? {
        deckId.flatMap { model.deck($0) }?[board].first { $0.key == entry.key }
    }

    var body: some View {
        let card = entry.card
        let summary = CardSummary(entry: entry)
        let owned = copiesOf(model.library.collection, card)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    CardImage(summary)
                        .frame(maxWidth: 300)
                        .frame(maxWidth: .infinity)
                        .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                    Text(summary.name)
                        .font(.cinzel(22, relativeTo: .title2))
                        .foregroundStyle(Color.kartickyHeading)
                    if card.printedName != nil, card.printedName != card.name {
                        Text(verbatim: card.name).font(.lore(17)).foregroundStyle(Color.kartickyLore)
                    }
                    HStack(spacing: 10) {
                        if !card.manaCost.isEmpty { ManaDots(cost: card.manaCost, size: 16) }
                        Text(verbatim: card.typeLine).font(.subheadline).foregroundStyle(Color.kartickyMuted)
                    }
                    if let text = card.oracleText, !text.isEmpty {
                        Text(verbatim: text)
                            .font(.body)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .gildedPanel(cornerRadius: 14)
                    }
                    HStack {
                        Text(owned > 0 ? "Ve sbírce máš \(owned)×" : "Ve sbírce ji nemáš")
                            .foregroundStyle(owned > 0 ? Color.kartickyPositive : Color.kartickyWarning)
                        Spacer()
                        PriceText(summary.price, showsChange: false)
                    }
                    .font(.subheadline.weight(.semibold))
                    if owned == 0 {
                        Button {
                            model.add(card, to: .wishlist)
                            wished += 1
                        } label: {
                            Label(wished > 0 ? "Přidáno do Chci" : "Do Chci", systemImage: "star.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.gold)
                        .disabled(wished > 0)
                    }
                    if let deckId, let inDeck { deckControls(inDeck, deckId: deckId) }
                    if deckId != nil {
                        Button { showsPrintings = true } label: {
                            Label("Změnit edici", systemImage: "rectangle.stack")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(Color.kartickyAccent)
                        .accessibilityHint("Vybereš tisk karty, který v balíčku opravdu máš")
                    }
                    HubPanel {
                        NavigationLink { CardDetailScreen(card: card) } label: {
                            HubRowLabel("Všechno o kartě", detail: "Jak funguje, verze, levnější alternativy", systemImage: "info.circle")
                        }
                    }
                    Text("Data o kartách: Scryfall")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .frame(maxWidth: .infinity)
                }
                .padding(20)
            }
            .kartickyScreenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: wished)
            .navigationDestination(isPresented: $showsPrintings) {
                PrintingPickerScreen(card: card, current: entry) { printing, finish in
                    if let deckId { model.changeDeckPrinting(entry.key, in: board, of: deckId, to: printing, finish: finish) }
                    dismiss()
                }
            }
        }
        // Skok do jiného balíčku nebo do Hledat z detailu karty: tenhle list by ho zakrýval.
        .environment(\.appLinks, AppLinks(
            openDeck: { id in
                dismiss()
                links.openDeck(id)
            },
            search: {
                dismiss()
                links.search()
            },
            scan: links.scan
        ))
        // Sheet dědí ze záložky místo pro spodní lištu (appTabBarClearance), ale lištu nemá.
        .contentMargins(.bottom, 0, for: .scrollContent)
    }

    /// Počet kusů a odebrání; dřív jen po podržení karty v seznamu.
    private func deckControls(_ current: CardEntry, deckId: String) -> some View {
        HStack(spacing: 12) {
            if board != .commander {
                Stepper(value: Binding(
                    get: { current.quantity },
                    set: { model.setDeckQuantity(current.key, in: board, of: deckId, to: $0) }
                ), in: 1...99) {
                    Text("V balíčku \(current.quantity)×")
                }
            } else {
                Text("Velitel balíčku")
                Spacer()
            }
            Button(role: .destructive) {
                dismiss()
                model.setDeckQuantity(current.key, in: board, of: deckId, to: 0)
            } label: {
                Label("Odebrat z balíčku", systemImage: "trash")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .font(.subheadline.weight(.semibold))
    }
}

#if DEBUG
#Preview("Rozbor") {
    ScrollView { DeckAnalysisPanel(deck: Library.sample.decks[0]).padding() }
        .kartickyScreenBackground()
}
#endif
