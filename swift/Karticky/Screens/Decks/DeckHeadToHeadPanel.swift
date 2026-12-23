import KartickyCore
import KartickyUI
import SwiftUI

/// Souboj dvou konkrétních balíčků z knihovny: vybereš soupeře a herní engine odehraje sérii her
/// jeden na jednoho (dva commander balíčky Commander se 40 životy, jinak souboj na 60 karet).
struct DeckHeadToHeadPanel: View {
    let deck: Deck
    /// Výsledek pro testy a náhledy; jinak se spočítá na pozadí.
    var precomputed: HeadToHead?
    @Environment(AppModel.self) private var model
    @State private var opponentId: String?
    @State private var result: HeadToHead?
    @State private var showsGames = false

    nonisolated static let games = 100

    private var opponents: [Deck] { headToHeadOpponents(for: deck, in: model.library.decks) }

    var body: some View {
        let shown = precomputed ?? result
        let selectedId = precomputed?.opponentId ?? opponentId
        VStack(alignment: .leading, spacing: 12) {
            Text("Souboj dvou balíčků")
                .font(.cinzel(17, relativeTo: .headline))
                .foregroundStyle(Color.kartickyHeading)
            Text(verbatim: deck.deckFormat == .commander
                ? "Postav tenhle balíček proti jinému svému commander balíčku: odehraje se \(Self.games) her Commanderu jeden na jednoho."
                : "Postav tenhle balíček proti jinému svému balíčku: odehraje se \(Self.games) soubojů na 20 životů.")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Soupeř", selection: Binding(get: { selectedId }, set: { opponentId = $0 })) {
                Text("Vyber balíček").tag(String?.none)
                ForEach(opponents) { other in
                    Text(verbatim: other.name).tag(String?.some(other.id))
                }
                // Náhledy a snapshoty: soupeř z předpočítaného výsledku nemusí být v ukázkové knihovně.
                if let precomputed, !opponents.contains(where: { $0.id == precomputed.opponentId }) {
                    Text(verbatim: precomputed.opponentName).tag(String?.some(precomputed.opponentId))
                }
            }
            .pickerStyle(.menu)
            .tint(Color.kartickyAccent)
            if let shown, shown.opponentId == selectedId {
                results(shown)
            } else if selectedId != nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Simuluji hry…")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gildedPanel()
        .task(id: TaskKey(deck: deck, opponentId: opponentId)) {
            guard precomputed == nil, let opponent = opponents.first(where: { $0.id == opponentId }) else { return }
            result = nil
            let deck = deck
            result = await Task.detached(priority: .utility) {
                simulateHeadToHead(deck, against: opponent, games: Self.games)
            }.value
        }
    }

    private struct TaskKey: Equatable {
        var deck: Deck
        var opponentId: String?
    }

    @ViewBuilder
    private func results(_ shown: HeadToHead) -> some View {
        let margin = (shown.confidence.upperBound - shown.confidence.lowerBound) / 2
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: deck.name)
            Spacer()
            Text(verbatim: "\(percent(shown.winRate)) ±\(percent(margin))")
                .foregroundStyle(Color.kartickyPrice)
        }
        .font(.subheadline.weight(.semibold))
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: shown.opponentName)
            Spacer()
            Text(verbatim: percent(shown.lossRate)).monospacedDigit()
        }
        .font(.subheadline)
        if shown.draws > 0 {
            Text(verbatim: "Nerozhodně (do limitu tahů): \(shown.draws)×").font(.footnote)
        }
        if let turn = shown.typicalWinTurn {
            Text(verbatim: "Když tvůj balíček vyhraje, obvykle v \(turn). tahu.").font(.footnote)
        }
        if !shown.played.isEmpty {
            Button("Projít odehrané hry") { showsGames = true }
                .buttonStyle(.kartickyQuiet)
                .sheet(isPresented: $showsGames) { SimulatedGamesSheet(entries: gameEntries(shown)) }
        }
    }

    private func gameEntries(_ shown: HeadToHead) -> [SimulatedGameEntry] {
        let deck = deck
        let opponent = model.library.decks.first { $0.id == shown.opponentId }
        return shown.played.map { game in
            SimulatedGameEntry(id: "\(game.id)", game: game) {
                opponent.map { replayHeadToHeadGame(deck, against: $0, game: game) }
            }
        }
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }
}

#if DEBUG
extension HeadToHead {
    /// Ukázkový výsledek pro náhledy a snapshoty.
    static var preview: HeadToHead {
        HeadToHead(
            opponentId: "preview", opponentName: "Elfové", commander: true, games: 100, wins: 58, draws: 3, typicalWinTurn: 9
        )
    }
}

#Preview {
    ScrollView { DeckHeadToHeadPanel(deck: Library.sample.decks[0], precomputed: .preview).padding() }
        .environment(AppModel.preview())
}
#endif
