import KartickyCore
import KartickyUI
import SwiftUI

/// Zkušební ruka: zamíchat, líznout 7, mulligan (London: po mulliganu vrátíš karty pod balíček,
/// v Commanderu je první zdarma) a hrát tahy: ve hře dvou hráčů začínající v prvním tahu nelíže.
struct SampleHandSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var game: SampleHand
    @State private var shuffles = 0
    @State private var zoomed: SampleHand.Card?
    @State private var playing = false
    private let commander: [CardEntry]

    init(deck: Deck) {
        commander = deck.commander
        var hand = SampleHand(deck)
        hand.newHand()
        _game = State(initialValue: hand)
    }

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader("Zkušební ruka", lore: "Zamíchej, lízni a rozhodni se", compact: true)
                    turnBar
                    summary
                    if game.stillToBottom > 0 {
                        Label(bottomHint(game.stillToBottom), systemImage: "arrow.down.to.line")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.kartickyWarning)
                    }
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(game.hand) { card in
                            Button {
                                if game.stillToBottom > 0 {
                                    withAnimation(.snappy) { game.putOnBottom(card.id) }
                                } else {
                                    zoomed = card
                                }
                            } label: {
                                CardImage(CardSummary(entry: card.entry))
                                    .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                                    .overlay(alignment: .bottom) {
                                        if game.stillToBottom > 0 {
                                            Image(systemName: "arrow.down.circle.fill")
                                                .font(.title2)
                                                .foregroundStyle(Color.kartickyWarning, .black.opacity(0.6))
                                                .padding(6)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(card.entry.card.printedName ?? card.entry.card.name))
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
                .padding(20)
            }
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Zkušební ruka")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            // Vlastní lišta: ve spodní liště nástrojů iOS 26 ukazuje jen ikony a nebylo by jasné,
            // co je mulligan a co další tah.
            .safeAreaInset(edge: .bottom) { actions }
            .sensoryFeedback(.impact(weight: .medium), trigger: shuffles)
            .navigationDestination(isPresented: $playing) {
                GoldfishScreen(start: game, commander: commander) {
                    playing = false
                    game.newHand()
                    shuffles += 1
                }
            }
            .sheet(item: $zoomed) { card in
                CardImage(CardSummary(entry: card.entry))
                    .padding(24)
                    .presentationDetents([.large])
                    .presentationBackground(.ultraThinMaterial)
                    .onTapGesture { zoomed = nil }
            }
        }
    }

    /// Tah, kdo začíná (jen ve hře dvou hráčů, dokud hra nezačala) a karta navíc (efekty karet).
    private var turnBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(game.turn == 0 ? "Úvodní ruka" : "Tah \(game.turn)")
                    .font(.cinzel(20, relativeTo: .title3))
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Líznout kartu", systemImage: "plus.rectangle.portrait") {
                    withAnimation(.snappy) { game.draw() }
                }
                .font(.subheadline.weight(.semibold))
                .disabled(game.library.isEmpty || game.stillToBottom > 0)
            }
            if !game.drawsOnFirstTurn && game.turn == 0 {
                KartickySegmented(selection: $game.onThePlay, options: [(true, "Začínám"), (false, "Jsem druhý")])
                    .accessibilityLabel("Kdo začíná")
            }
        }
    }

    /// „ťukni na 1 kartu / 2 karty / 5 karet“ (česká množná čísla).
    private func bottomHint(_ count: Int) -> LocalizedStringKey {
        switch count {
        case 1: "Mulligan: ťukni na kartu, kterou dáš pod balíček."
        case 2...4: "Mulligan: ťukni na \(count) karty, které dáš pod balíček."
        default: "Mulligan: ťukni na \(count) karet, které dáš pod balíček."
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            action("Nová ruka", systemImage: "shuffle") {
                withAnimation(.snappy) { game.newHand() }
                shuffles += 1
            }
            action("Mulligan", systemImage: "arrow.uturn.backward") {
                withAnimation(.snappy) { game.mulligan() }
                shuffles += 1
            }
            .disabled(game.mulligans >= 6)
            // Zkušební hra (Screens/Goldfish): s touhle rukou tah po tahu, země, mana a sesílání.
            action("Hrát", systemImage: "play.fill") { playing = true }
            .disabled(game.stillToBottom > 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func action(_ title: LocalizedStringKey, systemImage: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.title3)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(Color.kartickyAccent)
    }

    private var summary: some View {
        HStack(spacing: 10) {
            StatTile(value: Text(verbatim: "\(game.hand.count)"), label: Text("v ruce"))
            StatTile(value: Text(verbatim: "\(game.landsInHand)"), label: Text("zemí"))
            StatTile(value: Text(verbatim: "\(game.library.count)"), label: Text("v knihovně"))
            if game.mulligans > 0 {
                StatTile(value: Text(verbatim: "\(game.mulligans)"), label: Text("mulligan"), tint: .kartickyWarning)
            }
        }
    }
}

#if DEBUG
#Preview { SampleHandSheet(deck: Library.sample.decks[0]) }
#endif
