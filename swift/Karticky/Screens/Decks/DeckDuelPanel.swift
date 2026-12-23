import KartickyCore
import KartickyUI
import SwiftUI

/// Simulace balíčku na 60 karet (Standard, Pioneer, Modern…): souboje jeden na jednoho herním enginem
/// proti oficiálním turnajovým balíčkům a proti vlastním balíčkům bez velitele.
struct DeckDuelPanel: View {
    let deck: Deck
    /// Výsledek pro testy a náhledy; jinak se spočítá na pozadí.
    var precomputed: DuelSimulation?
    @Environment(AppModel.self) private var model
    @State private var simulation: DuelSimulation?
    @State private var showsAll = false
    @State private var showsGames = false

    nonisolated static let gamesEach = 40
    private static let shownRows = 6

    var body: some View {
        let simulated = precomputed ?? simulation
        VStack(alignment: .leading, spacing: 12) {
            Text("Simulace soubojů")
                .font(.cinzel(17, relativeTo: .headline))
                .foregroundStyle(Color.kartickyHeading)
            if let simulated {
                results(simulated)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Simuluji souboje…")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gildedPanel()
        .task(id: deck) {
            guard precomputed == nil else { return }
            simulation = nil
            let deck = deck
            let own = ownDuelOpponents(for: deck, in: model.library.decks)
            simulation = await Task.detached(priority: .utility) {
                simulateDuels(deck, own: own, gamesEach: Self.gamesEach)
            }.value
        }
    }

    @ViewBuilder
    private func results(_ simulated: DuelSimulation) -> some View {
        let margin = (simulated.confidence.upperBound - simulated.confidence.lowerBound) / 2
        Text(verbatim: "\(simulated.games) her jeden na jednoho proti \(simulated.matchups.count) balíčkům: oficiální turnajové "
            + "balíčky (Challenger Decky) a tvoje balíčky bez velitele. Oba hráče hraje stejná AI podle pravidel, bez sideboardu.")
            .font(.footnote)
            .foregroundStyle(Color.kartickyMuted)
            .fixedSize(horizontal: false, vertical: true)
        HStack(alignment: .firstTextBaseline) {
            Text("Celkem výher")
            Spacer()
            Text(verbatim: "\(percent(simulated.winRate)) ±\(percent(margin))")
                .foregroundStyle(Color.kartickyPrice)
        }
        .font(.subheadline.weight(.semibold))
        if let turn = simulated.typicalWinTurn {
            Text(verbatim: "Když vyhraje, obvykle v \(turn). tahu.").font(.footnote)
        } else {
            Text("V simulaci nevyhrál ani jednou.").font(.footnote)
        }
        Ornament("Soupeři od nejtěžšího")
        let rows = showsAll ? simulated.matchups : Array(simulated.matchups.prefix(Self.shownRows))
        ForEach(rows) { matchup in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: matchup.name).font(.subheadline)
                    if matchup.isOwn {
                        Text("tvůj balíček").font(.caption).foregroundStyle(Color.kartickyMuted)
                    }
                }
                Spacer(minLength: 8)
                Text(verbatim: percent(matchup.winRate))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
        if simulated.matchups.count > Self.shownRows {
            Button(showsAll ? "Ukázat míň" : "Ukázat všech \(simulated.matchups.count)") { showsAll.toggle() }
                .font(.footnote.weight(.semibold))
                .tint(Color.kartickyAccent)
        }
        if simulated.matchups.contains(where: { !$0.played.isEmpty }) {
            Button("Projít odehrané hry") { showsGames = true }
                .buttonStyle(.kartickyQuiet)
                .sheet(isPresented: $showsGames) { SimulatedGamesSheet(entries: gameEntries(simulated)) }
        }
        unread(simulated.unreadCards)
    }

    private func gameEntries(_ simulated: DuelSimulation) -> [SimulatedGameEntry] {
        let deck = deck
        let own = ownDuelOpponents(for: deck, in: model.library.decks)
        var entries: [SimulatedGameEntry] = []
        for matchup in simulated.matchups {
            for game in matchup.played {
                var numbered = game
                numbered.id = entries.count
                entries.append(SimulatedGameEntry(id: "\(matchup.id)#\(game.id)", game: numbered) {
                    replayDuelGame(deck, matchup: matchup, own: own, game: game)
                })
            }
        }
        return entries
    }

    @ViewBuilder
    private func unread(_ cards: [SimulationCardNote]) -> some View {
        let missing = cards.filter { $0.support == .none }.map(\.name)
        if !missing.isEmpty {
            Text(verbatim: "Těmhle kartám simulace nerozumí a nehraje je: \(missing.prefix(12).joined(separator: ", "))"
                + (missing.count > 12 ? " a dalších \(missing.count - 12)." : "."))
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }
}

#if DEBUG
extension DuelSimulation {
    /// Ukázkový výsledek pro náhledy a snapshoty.
    static var preview: DuelSimulation {
        DuelSimulation(
            matchups: [
                DuelMatchup(id: "a", name: "Mono-Red Aggro", isOwn: false, games: 40, wins: 11),
                DuelMatchup(id: "b", name: "Rakdos Vampires", isOwn: false, games: 40, wins: 15),
                DuelMatchup(id: "c", name: "Elfové", isOwn: true, games: 40, wins: 18),
                DuelMatchup(id: "d", name: "Azorius Control", isOwn: false, games: 40, wins: 21),
                DuelMatchup(id: "e", name: "Dimir Rogue", isOwn: false, games: 40, wins: 24),
                DuelMatchup(id: "f", name: "Gruul Stompy", isOwn: false, games: 40, wins: 26),
                DuelMatchup(id: "g", name: "Vehicle Rush", isOwn: false, games: 40, wins: 31)
            ],
            typicalWinTurn: 8,
            unreadCards: [SimulationCardNote(name: "Mirage Mirror", support: .none)]
        )
    }
}

#Preview {
    ScrollView { DeckDuelPanel(deck: Library.sample.decks[0], precomputed: .preview).padding() }
        .environment(AppModel.preview())
}
#endif
