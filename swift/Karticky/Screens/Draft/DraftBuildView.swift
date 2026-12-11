import KartickyCore
import KartickyUI
import SwiftUI

/// Stavba balíčku po draftu: navržený balíček (23 karet + 17 zemí), ťuknutím karty přesouváš
/// mezi balíčkem a sideboardem, základní země se nastaví krokováním. Uložení ho dá do Balíčků.
struct DraftBuildView: View {
    let model: DraftModel
    let save: () -> Void
    @State private var zoomed: DraftCard?

    private let columns = [GridItem(.adaptive(minimum: 84), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tvůj balíček")
                        .font(.cinzel(28, relativeTo: .largeTitle))
                        .foregroundStyle(Color.kartickyHeading)
                    Text("Draft je u konce, postav si balíček")
                        .font(.lore())
                        .foregroundStyle(Color.kartickyLore)
                }
                if let grade = model.grade {
                    DraftGradePanel(grade: grade)
                }
                summary
                Button("Navrhnout znovu", systemImage: "wand.and.stars") {
                    withAnimation(.snappy) { model.suggest() }
                }
                .font(.subheadline.weight(.semibold))
                .tint(.kartickyAccent)

                Ornament(verbatim: String(localized: "V balíčku · \(model.mainCards.count)"))
                grid(model.mainCards, inDeck: true)

                Ornament("Základní země")
                lands

                Ornament(verbatim: String(localized: "Sideboard · \(model.sideboardCards.count)"))
                grid(model.sideboardCards, inDeck: false)

                if let draft = model.draft, !draft.missedPicks().isEmpty {
                    Ornament("Rozbor výběrů")
                    DraftPickReview(draft: draft)
                }

                if let bots = model.draft?.botColors, !bots.isEmpty {
                    botSummary(bots)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .navigationTitle(Text(verbatim: model.draft?.pool.name ?? ""))
        .cardZoom(item: $zoomed) { $0.card }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(action: save) {
                Label("Uložit do Balíčků", systemImage: "tray.and.arrow.down")
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.gold)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
        }
        .sensoryFeedback(.selection, trigger: model.deck)
    }

    private var summary: some View {
        let creatures = model.mainCards.filter { $0.card.typeLine.contains("Creature") }.count
        let lands = model.deck.landCount + model.mainCards.filter { $0.card.typeLine.contains("Land") }.count
        let size = StatTile(
            value: Text(verbatim: "\(model.deckSize)/40"), label: Text("karet"),
            tint: model.deckSize == 40 ? .kartickyHeading : .kartickyWarning
        )
        let creatureTile = StatTile(value: Text(verbatim: "\(creatures)"), label: Text("bytostí"))
        let landTile = StatTile(value: Text(verbatim: "\(lands)"), label: Text("zemí"))
        let colorTile = StatTile(value: Text(verbatim: model.deckColors.isEmpty ? "–" : model.deckColors.joined())) {
            ManaDots(colors: ManaColor.from(model.deckColors), size: 16)
        }
        // Při velkém písmu se čtyři dlaždice nevejdou vedle sebe: dvě a dvě.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { size; creatureTile; landTile; colorTile }
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { size; creatureTile }
                GridRow { landTile; colorTile }
            }
        }
    }

    private func grid(_ cards: [DraftCard], inDeck: Bool) -> some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(cards) { card in
                Button {
                    withAnimation(.snappy) { model.toggle(card.id) }
                } label: {
                    CardImage(card.card)
                        .opacity(inDeck ? 1 : 0.6)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
                }
                .buttonStyle(.plain)
                // Ťuknutí přesouvá kartu, zvětšení je v podržení (jako ve výběru draftu).
                .contextMenu {
                    Button("Zvětšit", systemImage: "plus.magnifyingglass") { zoomed = card }
                }
                .accessibilityLabel(Text(verbatim: card.card.printedName ?? card.card.name))
                .accessibilityHint(inDeck ? Text("Přesune do sideboardu") : Text("Přidá do balíčku"))
                .accessibilityAction(named: Text("Zvětšit")) { zoomed = card }
            }
        }
    }

    private var lands: some View {
        VStack(spacing: 0) {
            ForEach(Array(manaOrder.enumerated()), id: \.element) { index, color in
                let count = model.deck.lands[color] ?? 0
                Stepper(value: Binding(get: { count }, set: { model.setLands(color, to: $0) }), in: 0...30) {
                    HStack(spacing: 10) {
                        ManaDots(colors: ManaColor.from([color]), size: 16)
                        Text(verbatim: Self.landName(color))
                        Spacer(minLength: 0)
                        Text(verbatim: "\(count)")
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(count > 0 ? Color.kartickyHeading : Color.kartickyMuted)
                    }
                }
                .padding(.vertical, 6)
                if index < manaOrder.count - 1 { Divider() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .gildedPanel()
    }

    private func botSummary(_ bots: [[String]]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Soupeři draftovali")
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Color.kartickyLore)
            // Mřížka místo řádku: sedm botů se při velkém písmu nevejde vedle sebe.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(Array(bots.enumerated()), id: \.offset) { _, colors in
                    ManaDots(colors: ManaColor.from(colors), size: 12)
                }
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }

    /// Česká jména základních zemí.
    static func landName(_ color: String) -> String {
        switch color {
        case "W": String(localized: "Pláně")
        case "U": String(localized: "Ostrov")
        case "B": String(localized: "Bažina")
        case "R": String(localized: "Hora")
        default: String(localized: "Les")
        }
    }
}
