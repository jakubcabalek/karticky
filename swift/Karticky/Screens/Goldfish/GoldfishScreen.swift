import KartickyCore
import KartickyUI
import SwiftUI

/// Zkušební hra (goldfish): pokračování zkušební ruky tah po tahu. Ťuknutí na kartu v ruce ji zahraje
/// (země jedna za tah, kouzlo zaplatí manou z bojiště), ťuknutí na kartu na bojišti ji klepne nebo
/// odklepne, podržení nabídne další možnosti. Velitel se sesílá ze zóny velitele s daní.
struct GoldfishScreen: View {
    @State private var game: Goldfish
    @State private var message: String?
    @State private var zoomed: Goldfish.Card?
    @State private var played = 0
    @State private var refused = 0
    let restart: () -> Void

    init(start: SampleHand, commander: [CardEntry], restart: @escaping () -> Void) {
        _game = State(initialValue: Goldfish(keeping: start, commander: commander))
        self.restart = restart
    }

    /// Pro náhledy a snímky: hra už rozehraná.
    init(game: Goldfish) {
        _game = State(initialValue: game)
        restart = {}
    }

    private let handColumns = [GridItem(.adaptive(minimum: 96), spacing: 10)]
    private let fieldColumns = [GridItem(.adaptive(minimum: 84), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.kartickyWarning)
                        .transition(.opacity)
                }
                if !game.commandZone.isEmpty { commandZone }
                battlefield
                hand
                graveyard
            }
            .padding(20)
        }
        .kartickyScreenBackground()
        .navigationTitle("Zkušební hra")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { actions }
        .sensoryFeedback(.impact(weight: .light), trigger: played)
        .sensoryFeedback(.warning, trigger: refused)
        .sheet(item: $zoomed) { card in
            CardImage(CardSummary(entry: card.entry))
                .padding(24)
                .presentationDetents([.large])
                .presentationBackground(.ultraThinMaterial)
                .onTapGesture { zoomed = nil }
        }
    }

    // MARK: - Hlavička: tah, země, mana

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Tah \(game.turn)")
                    .font(.cinzel(24, relativeTo: .title2))
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Label(
                    game.landPlayed ? "Země zahraná" : "Můžeš zahrát zemi",
                    systemImage: game.landPlayed ? "checkmark" : "mountain.2"
                )
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(game.landPlayed ? Color.kartickyMuted : Color.kartickyPositive)
            }
            GoldfishManaRow(mana: game.availableMana)
            Text(verbatim: "V ruce \(game.hand.count) · v knihovně \(game.library.count) · na hřbitově \(game.graveyard.count)")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
        }
    }

    // MARK: - Zóny

    private var commandZone: some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Zóna velitele")
            LazyVGrid(columns: handColumns, spacing: 10) {
                ForEach(game.commandZone) { card in
                    playable(card) {
                        Text(verbatim: "\(game.cost(of: card).total) many")
                    }
                }
            }
        }
    }

    @ViewBuilder private var battlefield: some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament(verbatim: "Bojiště · \(game.battlefield.count)")
            if game.battlefield.isEmpty {
                Text("Zatím nic. Zahraj zemi z ruky.")
                    .font(.subheadline)
                    .foregroundStyle(Color.kartickyMuted)
            } else {
                LazyVGrid(columns: fieldColumns, spacing: 10) {
                    ForEach(game.battlefield) { permanent in
                        Button {
                            withAnimation(.snappy) { game.toggleTapped(permanent.id) }
                        } label: {
                            CardImage(CardSummary(entry: permanent.card.entry))
                                .rotationEffect(.degrees(permanent.tapped ? 12 : 0))
                                .scaleEffect(permanent.tapped ? 0.9 : 1)
                                .opacity(permanent.tapped ? 0.55 : 1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: name(permanent.card) + (permanent.tapped ? ", klepnutá" : "")))
                        .accessibilityHint("Klepne nebo odklepne kartu.")
                        .contextMenu {
                            Button(permanent.tapped ? "Odklepnout" : "Klepnout", systemImage: "arrow.turn.up.right") {
                                game.toggleTapped(permanent.id)
                            }
                            Button(
                                game.isCommander(permanent.id) ? "Do zóny velitele" : "Na hřbitov",
                                systemImage: game.isCommander(permanent.id) ? "crown" : "trash"
                            ) {
                                withAnimation(.snappy) { game.remove(permanent.id) }
                            }
                            Button("Zpět do ruky", systemImage: "hand.raised") {
                                withAnimation(.snappy) { game.returnToHand(permanent.id) }
                            }
                            Button("Zvětšit", systemImage: "plus.magnifyingglass") { zoomed = permanent.card }
                        }
                    }
                }
            }
        }
    }

    private var hand: some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament(verbatim: "Ruka · \(game.hand.count)")
            LazyVGrid(columns: handColumns, spacing: 10) {
                ForEach(game.hand) { card in
                    playable(card) {
                        if isLand(card) {
                            Text(game.landPlayed ? "zem už byla" : "zahrát zemi")
                        } else {
                            Text(verbatim: "\(game.cost(of: card).total) many")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var graveyard: some View {
        if !game.graveyard.isEmpty {
            DisclosureGroup {
                LazyVGrid(columns: fieldColumns, spacing: 10) {
                    ForEach(game.graveyard) { card in
                        CardImage(CardSummary(entry: card.entry))
                            .contextMenu {
                                Button("Zpět do ruky", systemImage: "hand.raised") {
                                    withAnimation(.snappy) { game.returnToHand(card.id) }
                                }
                            }
                    }
                }
                .padding(.top, 8)
            } label: {
                Text(verbatim: "Hřbitov · \(game.graveyard.count)")
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
            }
            .tint(Color.kartickyHeading)
        }
    }

    /// Karta v ruce nebo v zóně velitele: ťuknutí zahraje, šedá = teď nejde zaplatit.
    private func playable<Caption: View>(_ card: Goldfish.Card, @ViewBuilder caption: () -> Caption) -> some View {
        let ready = isLand(card) ? !game.landPlayed : game.canAfford(card)
        return Button { play(card) } label: {
            VStack(spacing: 4) {
                CardImage(CardSummary(entry: card.entry))
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 3)
                    .opacity(ready ? 1 : 0.6)
                caption()
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ready ? Color.kartickyPositive : Color.kartickyMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: name(card)))
        .accessibilityHint(ready ? "Zahraje kartu." : "Teď na ni nemáš manu.")
        .contextMenu {
            Button("Zahrát zdarma", systemImage: "gift") {
                withAnimation(.snappy) { _ = game.play(card.id, free: true) }
                played += 1
            }
            Button("Zvětšit", systemImage: "plus.magnifyingglass") { zoomed = card }
        }
        .transition(.scale.combined(with: .opacity))
    }

    private func play(_ card: Goldfish.Card) {
        var result = Goldfish.PlayResult.notFound
        withAnimation(.snappy) {
            result = game.play(card.id)
            switch result {
            case .played, .notFound: message = nil
            case .landAlreadyPlayed: message = "V tomhle tahu už jsi zemi zahrál."
            case .notEnoughMana:
                message = "Na \(name(card)) nemáš dost many (\(game.cost(of: card).total)). Podrž kartu pro zahrání zdarma."
            }
        }
        if result == .played { played += 1 } else { refused += 1 }
    }

    private func isLand(_ card: Goldfish.Card) -> Bool {
        card.entry.card.typeLine.components(separatedBy: " // ")[0].contains("Land")
    }

    private func name(_ card: Goldfish.Card) -> String {
        card.entry.card.printedName ?? card.entry.card.name
    }

    // MARK: - Akce

    private var actions: some View {
        HStack(spacing: 10) {
            action("Nová hra", systemImage: "shuffle") { restart() }
            action("Líznout", systemImage: "plus.rectangle.portrait") {
                withAnimation(.snappy) { game.draw() }
            }
            .disabled(game.library.isEmpty)
            action("Další tah", systemImage: "forward.frame") {
                withAnimation(.snappy) {
                    game.nextTurn()
                    message = nil
                }
                played += 1
            }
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
}

#if DEBUG
extension Goldfish {
    /// Rozehraná hra s Atraxou z ukázkové knihovny: dva tahy, na bojišti země (a co šlo seslat).
    static func preview() -> Goldfish {
        let deck = Library.sample.decks[0]
        var start = SampleHand(deck)
        var random = PreviewRandom()
        start.newHand(using: &random)
        var game = Goldfish(keeping: start, commander: deck.commander)
        for turn in 1...3 {
            if let land = game.hand.first(where: { $0.entry.card.typeLine.contains("Land") }) { game.play(land.id) }
            if let spell = game.hand.first(where: { !$0.entry.card.typeLine.contains("Land") && game.canAfford($0) }) {
                game.play(spell.id)
            }
            if turn < 3 { game.nextTurn() }
        }
        return game
    }
}

#Preview {
    NavigationStack { GoldfishScreen(game: .preview()) }
}
#endif
