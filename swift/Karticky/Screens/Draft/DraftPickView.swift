import KartickyCore
import KartickyUI
import SwiftUI

/// Výběr karty z boosteru: ťuknutí kartu označí, druhé ťuknutí nebo „Vybrat“ ji vezme.
/// Podržení ukáže kartu zvětšenou. Nahoře kolikátý booster a výběr, kam se posílá a tvoje barvy.
struct DraftPickView: View {
    let model: DraftModel
    @State private var selected: Int?
    @State private var zoomed: DraftCard?
    @State private var showingPicks = false
    /// Rada: zlatá značka u karty, kterou by na tvém místě vzal bot.
    @AppStorage("draft.showAdvice") private var showAdvice = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        if let draft = model.draft {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(draft)
                    Toggle(isOn: $showAdvice.animation(.snappy)) {
                        Label("Poradit, co vzít", systemImage: "lightbulb")
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(.kartickyAccent)
                    .foregroundStyle(Color.kartickyLore)
                    let advice = showAdvice ? draft.suggestedPick?.id : nil
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(draft.currentPack) { card in
                            cardButton(card, advised: card.id == advice)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .navigationTitle(Text(verbatim: draft.pool.name))
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(draft) }
            .sensoryFeedback(.impact(weight: .medium), trigger: model.pickCount)
            .sensoryFeedback(.selection, trigger: selected)
            .onChange(of: model.pickCount) { selected = nil }
            // Stejné zvětšení jako v detailu karty: celá obrazovka, přiblížení prsty, text karty.
            .cardZoom(item: $zoomed) { $0.card }
            .sheet(isPresented: $showingPicks) {
                DraftPicksSheet(cards: draft.myPicks)
            }
        }
    }

    private func header(_ draft: Draft) -> some View {
        let colors = leaningColors(draft.myPicks.map(\.card), pool: draft.pool)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Booster \(draft.round + 1) ze 3 · výběr \(draft.pick + 1)")
                .font(.cinzel(20, relativeTo: .title3))
                .foregroundStyle(Color.kartickyHeading)
                .monospacedDigit()
            // Při velkém písmu se směr a barvy nevejdou na řádek: pod sebe.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    passDirection(draft)
                    if !colors.isEmpty {
                        Text(verbatim: "·")
                        yourColors(colors)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    passDirection(draft)
                    if !colors.isEmpty { yourColors(colors) }
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.kartickyLore)
        }
        .padding(.top, 4)
    }

    private func passDirection(_ draft: Draft) -> some View {
        Label(
            draft.passesLeft ? "Posíláš doleva" : "Posíláš doprava",
            systemImage: draft.passesLeft ? "arrow.left" : "arrow.right"
        )
        .labelStyle(.titleAndIcon)
    }

    private func yourColors(_ colors: [String]) -> some View {
        HStack(spacing: 6) {
            Text("Tvoje barvy")
            ManaDots(colors: ManaColor.from(colors), size: 14)
        }
    }

    private func cardButton(_ card: DraftCard, advised: Bool) -> some View {
        let isSelected = selected == card.id
        return Button {
            if isSelected {
                withAnimation(.snappy) { model.take(card.id) }
            } else {
                withAnimation(.snappy(duration: 0.2)) { selected = card.id }
            }
        } label: {
            CardImage(card.card)
                .shadow(color: isSelected ? Color.kartickyAccent.opacity(0.7) : .black.opacity(0.4), radius: isSelected ? 10 : 6, y: 4)
                .overlay {
                    if isSelected {
                        CardShape().strokeBorder(Color.kartickyAccent, lineWidth: 3)
                    }
                }
                .overlay(alignment: .top) {
                    if advised {
                        Label("Rada", systemImage: "lightbulb.fill")
                            .font(.caption2.weight(.bold))
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(Color.kartickyOnAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.kartickyAccent))
                            .offset(y: -8)
                            .accessibilityHidden(true)
                    }
                }
                .scaleEffect(isSelected ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Vybrat", systemImage: "checkmark") { withAnimation(.snappy) { model.take(card.id) } }
            Button("Zvětšit", systemImage: "plus.magnifyingglass") { zoomed = card }
        }
        .accessibilityLabel(Text(verbatim: card.card.printedName ?? card.card.name))
        .accessibilityValue(advised ? Text("Doporučeno") : Text(verbatim: ""))
        .accessibilityHint(isSelected ? Text("Ťukni znovu a kartu si vezmeš") : Text("Označí kartu"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func bottomBar(_ draft: Draft) -> some View {
        HStack(spacing: 10) {
            Button {
                showingPicks = true
            } label: {
                VStack(spacing: 2) {
                    Text(verbatim: "\(draft.myPicks.count)")
                        .font(.cinzel(18, relativeTo: .headline))
                        .monospacedDigit()
                    Text("karet").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.kartickyAccent)
                .padding(.horizontal, 8)
                .frame(minWidth: 56, minHeight: 50)
                .gildedPanel(cornerRadius: 14)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Tvoje karty: \(draft.myPicks.count)"))

            if let id = selected, let card = draft.currentPack.first(where: { $0.id == id }) {
                Button {
                    withAnimation(.snappy) { model.take(id) }
                } label: {
                    Text("Vybrat \(card.card.printedName ?? card.card.name)")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.gold)
            } else {
                Text("Ťukni na kartu, kterou chceš")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.kartickyMuted)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .gildedPanel(cornerRadius: 14)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }
}

/// Karty, které už máš, seřazené podle barvy a many.
struct DraftPicksSheet: View {
    let cards: [DraftCard]
    @Environment(\.dismiss) private var dismiss
    @State private var zoomed: DraftCard?
    private let columns = [GridItem(.adaptive(minimum: 90), spacing: 8)]

    private var sorted: [DraftCard] {
        func colorRank(_ card: DraftCard) -> Int {
            let colors = card.card.colors
            if colors.count > 1 { return 5 }
            return colors.first.flatMap { manaOrder.firstIndex(of: $0) } ?? 6
        }
        return cards.sorted {
            colorRank($0) == colorRank($1) ? ($0.card.cmc ?? 0) < ($1.card.cmc ?? 0) : colorRank($0) < colorRank($1)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if cards.isEmpty {
                    ContentUnavailableView("Zatím nic", systemImage: "rectangle.stack", description: Text("Vybrané karty se ukážou tady."))
                        .foregroundStyle(Color.kartickyLore)
                } else {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(sorted) { card in
                            Button { zoomed = card } label: {
                                CardImage(card.card)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: card.card.printedName ?? card.card.name))
                            .accessibilityHint("Zvětší kartu přes celou obrazovku.")
                        }
                    }
                    .padding(16)
                }
            }
            .kartickyScreenBackground()
            .navigationTitle(Text("Tvoje karty · \(cards.count)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .cardZoom(item: $zoomed) { $0.card }
    }
}
