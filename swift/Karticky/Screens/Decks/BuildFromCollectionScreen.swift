import KartickyCore
import KartickyUI
import SwiftUI

/// „Co poskládám ze sbírky“: velitelé ze sbírky s tím, kolik z doporučeného balíčku (EDHREC) už mám,
/// a témata na 60karetní balíček z toho, co mám. „Vytvořit návrh“ založí online návrh balíčku
/// (karty ze sbírky, chybějící jako „chybí“); sbírka se nemění. Hotový návrh se otevře ťuknutím.
struct BuildFromCollectionScreen: View {
    @State var build = CollectionBuildModel()
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Návrhy vytvořené tady (id výsledku nebo tématu → id balíčku).
    @State private var created: [String: String] = [:]
    @State private var createdCount = 0
    @State private var opened: OpenedDeck?

    var body: some View {
        let themes = CollectionBuild.themes(model.library.collection)
        List {
            ScreenHeader("Co poskládám", lore: "Balíčky z karet, které už máš", compact: true)
                .kartickyHeaderRow()
            Section {
                Text("""
                    Z karet, které máš ve sbírce. Velitelé podle EDHREC, témata podle kmenů tvorů a artefaktů. \
                    Návrh se uloží mezi online návrhy, sbírka se nemění.
                    """)
                    .font(.footnote).foregroundStyle(Color.kartickyLore)
                    .listRowBackground(Color.clear)
            }
            Section {
                commanders
            } header: {
                Ornament("Commander")
            }
            Section {
                if themes.isEmpty {
                    Text("Ve sbírce zatím není kmen tvorů ani artefakty aspoň na 8 karet.")
                        .font(.footnote).foregroundStyle(Color.kartickyMuted)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(themes) { theme in
                        themeRow(theme).listRowBackground(Color.clear)
                    }
                }
            } header: {
                Ornament("Z toho, co máš · 60 karet")
            }
            Section {
                Text("Doporučení: EDHREC · Data o kartách: Scryfall")
                    .font(.footnote).foregroundStyle(Color.kartickyMuted)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Co poskládám ze sbírky")
        .toolbar(.visible, for: .navigationBar)
        .task { await build.load(model.library.collection) }
        .sensoryFeedback(.success, trigger: createdCount)
        .sheet(item: $opened) { deck in
            NavigationStack {
                DeckDetailScreen(deckId: deck.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Zavřít") { opened = nil }
                        }
                    }
            }
        }
    }

    @ViewBuilder private var commanders: some View {
        let results = build.sorted
        ForEach(results) { result in
            commanderRow(result).listRowBackground(Color.clear)
        }
        switch build.phase {
        case .idle, .loading:
            HStack(spacing: 10) {
                ProgressView()
                if case .loading(let done, let total) = build.phase, total > 0 {
                    Text("Počítám velitele ze sbírky… \(done)/\(total)")
                } else {
                    Text("Počítám velitele ze sbírky…")
                }
            }
            .font(.footnote).foregroundStyle(Color.kartickyLore)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        case .failed:
            VStack(spacing: 8) {
                Text("Doporučení se nepodařilo stáhnout. Zkontroluj internet.")
                    .font(.footnote).foregroundStyle(Color.kartickyLore)
                Button("Zkusit znovu") { Task { await build.load(model.library.collection) } }.buttonStyle(.gold)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        case .loaded where results.isEmpty:
            Text("Ve sbírce není legendární tvor, který by mohl být velitelem.")
                .font(.footnote).foregroundStyle(Color.kartickyMuted)
                .listRowBackground(Color.clear)
        case .loaded:
            EmptyView()
        }
    }

    private func commanderRow(_ result: CollectionBuildModel.Result) -> some View {
        let card = result.candidate.card
        let summary = CardSummary(entry: CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil))
        let plan = result.plan
        let missing = plan.size - plan.ownedCount
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ZoomableCardImage(card: card, width: typeSize.isAccessibilitySize ? 64 : 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.name).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                    ManaDots(colors: ManaColor.from(card.colorIdentity).filter { $0 != .colorless }, size: 14)
                    Text("Máš \(plan.ownedCount) / \(plan.size) karet")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.kartickyPositive)
                    HStack(spacing: 4) {
                        Text("chybí \(missing)")
                        if let price = result.price {
                            Text(verbatim: "·")
                            Text("za")
                            PriceText(price, showsChange: false)
                        }
                    }
                    .font(.caption).foregroundStyle(Color.kartickyMuted)
                }
            }
            createButton(for: result.id) { model.createDeck(from: result) }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }

    private func themeRow(_ theme: CollectionTheme) -> some View {
        let spells = min(theme.cards.count, CollectionBuild.themeSpells)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(verbatim: theme.title).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                if theme.colors.isEmpty {
                    Text("bezbarvý").font(.caption).foregroundStyle(Color.kartickyMuted)
                } else {
                    ManaDots(colors: ManaColor.from(theme.colors), size: 14)
                }
            }
            Text("\(spells) karet ze sbírky: \(theme.cards.prefix(3).map(\.name).joined(separator: ", "))…")
                .font(.caption).foregroundStyle(Color.kartickyLore)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
            createButton(for: theme.id) { model.createDeck(from: theme) }
        }
        .padding(.vertical, 6)
    }

    /// „Vytvořit návrh“, po vytvoření „Otevřít návrh“ (detail balíčku).
    @ViewBuilder
    private func createButton(for key: String, create: @escaping () -> String) -> some View {
        if let deckId = created[key], model.deck(deckId) != nil {
            Button { opened = OpenedDeck(id: deckId) } label: {
                Label("Otevřít návrh", systemImage: "arrow.right.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Color.kartickyHeading)
        } else {
            Button {
                created[key] = create()
                createdCount += 1
            } label: {
                Label("Vytvořit návrh", systemImage: "plus.rectangle.on.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.gold)
        }
    }
}

private struct OpenedDeck: Identifiable {
    let id: String
}

#if DEBUG
extension CollectionBuildModel {
    /// Ukázkový výsledek pro náhledy (Atraxa ze sbírky, bez sítě).
    static func sample(_ library: Library) -> CollectionBuildModel {
        guard let atraxa = library.collection.first(where: { $0.card.name.hasPrefix("Atraxa") })?.card else {
            return CollectionBuildModel(results: [])
        }
        func card(_ name: String, _ decks: Int) -> EdhrecCard {
            EdhrecCard(id: Edhrec.slug(name), name: name, decks: decks, potentialDecks: 47_107)
        }
        let owned = ["Sol Ring", "Counterspell", "Swords to Plowshares", "Cultivate", "Rhystic Study"].map { card($0, 40_000) }
        let missing = ["Doubling Season", "Evolution Sage", "Deepglow Skate"].map { card($0, 20_000) }
        let plan = CommanderPlan(commander: atraxa.name, size: 99, owned: owned, missing: missing)
        return CollectionBuildModel(results: [
            Result(candidate: CommanderCandidate(card: atraxa, fitting: 12), plan: plan, price: 312.4)
        ])
    }
}

#Preview("Co poskládám ze sbírky") {
    NavigationStack { BuildFromCollectionScreen(build: .sample(.sample)) }.environment(AppModel.preview())
}
#endif
