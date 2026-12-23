import KartickyCore
import KartickyUI
import SwiftUI

/// „Balíček naskenován“ (docs/redesign/BalicekUlozit.dc.html): název, velitel (navržený: jediná
/// legendární bytost v barvách balíčku), přehled jazyků, kontrola jen nejistých karet,
/// „Přidat karty i do sbírky“ a Uložit. Karty pro Sbírku, Chci a existující balíčky se uloží
/// stejným tlačítkem.
struct DeckScannedScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let scan: ScanController
    /// Uloženo; dostane id nového balíčku, pokud nějaký vznikl.
    let onSaved: (String?) -> Void

    @State private var name = ""
    @State private var commanderId: String?
    @State private var commanderTouched = false
    @State private var alsoToCollection = true

    private var batch: ScanBatch { scan.batch }
    private var deckItems: [ScanItem] { batch.items(for: .newDeck) }
    private var commander: ScanItem? {
        commanderTouched ? deckItems.first { $0.id == commanderId } : suggestedCommander(deckItems)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button("Skenovat dál", systemImage: "chevron.backward") { dismiss() }
                    .font(.body)
                    .foregroundStyle(Color.kartickyAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(deckItems.isEmpty ? "Karty naskenovány" : "Balíček naskenován")
                        .font(.cinzel(28))
                        .foregroundStyle(Color.kartickyHeading)
                        .accessibilityAddTraits(.isHeader)
                    Text(summary)
                        .font(.lore())
                        .foregroundStyle(Color.kartickyLore)
                }
                if !deckItems.isEmpty { deckSection }
                languages
                if !batch.toCheck.isEmpty { checkSection }
                otherDestinations
                if !deckItems.isEmpty {
                    Toggle(isOn: $alsoToCollection) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Přidat karty i do sbírky").font(.body.weight(.semibold))
                            Text("Ať víš, co máš").font(.footnote).foregroundStyle(Color.kartickyMuted)
                        }
                    }
                    .tint(Color.kartickyAccent)
                }
                Button(deckItems.isEmpty ? "Uložit" : "Uložit balíček") { save() }
                    .buttonStyle(.gold)
                    .frame(maxWidth: .infinity)
                    .disabled(batch.items.isEmpty || !batch.waiting.isEmpty)
                Text("Data o kartách: Scryfall")
                    .font(.caption2)
                    .foregroundStyle(Color.kartickyMuted)
                    .frame(maxWidth: .infinity)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .kartickyScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if name.isEmpty { name = suggestedName }
        }
    }

    private var summary: String {
        let price = formatPrice(batch.value(.eur), .eur)
        let count = batch.languages.count
        let languages = count == 1 ? "v 1 jazyce" : (count < 5 ? "ve" : "v") + " \(count) jazycích"
        return "\(cardCount(batch.cardCount)) \(languages), hodnota \(price)"
    }

    private var suggestedName: String {
        suggestedCommander(deckItems).map { $0.card.printedName ?? $0.card.name } ?? String(localized: "Nový balíček")
    }

    // MARK: - Balíček

    private var deckSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Název").font(.caption.weight(.bold)).textCase(.uppercase).foregroundStyle(Color.kartickyLore)
                TextField("Název balíčku", text: $name)
                    .submitLabel(.done)
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.kartickyChip))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.kartickyGoldLine, lineWidth: 1))
            }
            HStack(spacing: 12) {
                if let commander {
                    CardImage(url: commander.card.imageSmall, name: commander.card.printedName ?? commander.card.name)
                        .frame(width: 48)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Commander · velitel").font(.caption.weight(.bold)).foregroundStyle(Color.kartickyLore)
                    Text(commander.map { $0.card.printedName ?? $0.card.name } ?? String(localized: "Bez velitele"))
                        .font(.headline)
                    if commander != nil, !commanderTouched {
                        Text("Jediná legendární bytost v barvách balíčku")
                            .font(.footnote).foregroundStyle(Color.kartickyMuted)
                    }
                }
                Spacer(minLength: 0)
                Menu("Změnit") {
                    Button("Bez velitele") { pickCommander(nil) }
                    ForEach(deckItems.filter { $0.card.typeLine.contains("Legendary") }) { item in
                        Button(item.card.printedName ?? item.card.name) { pickCommander(item.id) }
                    }
                }
                .foregroundStyle(Color.kartickyAccent)
            }
            .padding(14)
            .gildedPanel()
        }
    }

    private func pickCommander(_ id: String?) {
        commanderTouched = true
        commanderId = id
    }

    private var languages: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(batch.languages, id: \.lang) { entry in
                    KartickyChip(Text(verbatim: "\(czechLanguageName(entry.lang)) \(entry.count)")) {
                        LanguageBadge(entry.lang)
                    } badge: {
                        EmptyView()
                    }
                }
            }
            .padding(.trailing, 20)
        }
        // Štítky jdou posunout až k okraji obrazovky, ne useknout u okraje obsahu.
        .scrollClipDisabled()
    }

    // MARK: - Kontrola

    @ViewBuilder private func checkActions(_ item: ScanItem) -> some View {
        Button("Ano", systemImage: "checkmark") { scan.confirm(item.id) }
            .buttonStyle(ScanChipStyle(selected: true))
        AlternativesMenu(
            item: item,
            onReplace: { scan.replace(item.id, with: $0) },
            onLoad: { try await scan.loadAlternatives(item.id) }
        )
        Button("Vyřadit", systemImage: "trash") { scan.remove(item.id) }
            .buttonStyle(ScanChipStyle())
    }

    private var checkSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament(verbatim: "Zkontroluj \(batch.toCheck.count) " + czechPlural(batch.toCheck.count, "kartu", "karty", "karet"))
            ForEach(batch.toCheck) { item in
                VStack(alignment: .leading, spacing: 8) {
                    ScannedCardRow(item: item)
                    // Na úzkém displeji nebo s velkým písmem pod sebou, jinak se „Jiná edice“ zkrátí.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { checkActions(item) }
                        VStack(alignment: .leading, spacing: 8) { checkActions(item) }
                    }
                }
                .padding(14)
                .gildedPanel()
            }
        }
    }

    // MARK: - Ostatní cíle

    @ViewBuilder private var otherDestinations: some View {
        let collection = batch.items(for: .collection).reduce(0) { $0 + $1.quantity }
        let wishlist = batch.items(for: .wishlist).reduce(0) { $0 + $1.quantity }
        let decks = model.library.decks.compactMap { deck -> (String, Int)? in
            let count = batch.items(for: .deck(deck.id)).reduce(0) { $0 + $1.quantity }
            return count > 0 ? (deck.name, count) : nil
        }
        if collection > 0 || wishlist > 0 || !decks.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if collection > 0 { Label("Do sbírky: \(collection)", systemImage: "square.grid.2x2") }
                if wishlist > 0 { Label("Do Chci: \(wishlist)", systemImage: "star") }
                ForEach(decks, id: \.0) { deck in
                    Label("Do balíčku \(deck.0): \(deck.1)", systemImage: "rectangle.portrait.on.rectangle.portrait")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Color.kartickyHeading)
        }
    }

    private func save() {
        let hasDeck = !deckItems.isEmpty
        let deckId = scan.finish(
            into: model, deckName: name, commanderItemId: commander?.id, alsoToCollection: alsoToCollection && hasDeck
        )
        onSaved(hasDeck ? deckId : nil)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        DeckScannedScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: .sample)) { _ in }
    }
    .environment(AppModel.preview())
    .preferredColorScheme(.dark)
}
#endif
