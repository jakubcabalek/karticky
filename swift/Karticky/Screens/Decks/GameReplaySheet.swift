import KartickyCore
import KartickyUI
import SwiftUI

/// Jedna hra ze simulace v seznamu: co se o ní ví a jak ji přehrát se záznamem.
struct SimulatedGameEntry: Identifiable {
    let id: String
    let game: SimulatedGame
    /// Přehraje hru znovu se záznamem (stejné semínko = stejná hra). Běží na pozadí.
    let load: @Sendable () -> GameReplay?
}

/// Seznam her ze simulace; ťuknutím se hra přehraje a ukáže tah po tahu.
struct SimulatedGamesSheet: View {
    let entries: [SimulatedGameEntry]
    @Environment(\.dismiss) private var dismiss
    @State private var filter = GameFilter.all

    private enum GameFilter: String, CaseIterable, Identifiable {
        case all, wins, losses
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .all: "Všechny"
            case .wins: "Výhry"
            case .losses: "Prohry"
            }
        }
    }

    private var shown: [SimulatedGameEntry] {
        switch filter {
        case .all: entries
        case .wins: entries.filter(\.game.won)
        case .losses: entries.filter { !$0.game.won }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Odehrané hry")
                        .font(.cinzel(20, relativeTo: .title3))
                        .foregroundStyle(Color.kartickyHeading)
                        .listRowBackground(Color.clear)
                    Picker("Které hry", selection: $filter) {
                        ForEach(GameFilter.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(shown) { entry in
                        NavigationLink {
                            GameReplayScreen(entry: entry)
                        } label: {
                            row(entry.game)
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.plain)
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Odehrané hry")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
        }
    }

    private func row(_ game: SimulatedGame) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Hra \(game.id + 1)").font(.body.weight(.semibold))
                Spacer()
                Text(verbatim: outcome(game))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(game.won ? Color.kartickyPositive : Color.kartickyMuted)
            }
            Text(verbatim: "proti: " + game.opponents.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func outcome(_ game: SimulatedGame) -> String {
        if game.won { return "výhra v \(game.turns). tahu" }
        if game.draw { return "nerozhodně" }
        let place = game.opponents.count > 1 ? "\(game.place). místo" : "prohra"
        return game.loss.map { "\(place), \($0.label)" } ?? place
    }
}

/// Záznam jedné hry tah po tahu.
struct GameReplayScreen: View {
    let entry: SimulatedGameEntry
    /// Záznam pro testy a náhledy; jinak se hra přehraje na pozadí.
    var preloaded: GameReplay?
    @State private var replay: GameReplay?
    @State private var missing = false

    var body: some View {
        Group {
            if let replay = preloaded ?? replay {
                log(replay)
            } else if missing {
                ContentUnavailableView(
                    "Hru nejde přehrát", systemImage: "questionmark.circle",
                    description: Text("Soupeřův balíček se mezitím změnil nebo už neexistuje.")
                )
            } else {
                ProgressView("Přehrávám hru…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Hra \(entry.game.id + 1)")
        .task {
            guard preloaded == nil, replay == nil else { return }
            let load = entry.load
            let loaded = await Task.detached(priority: .userInitiated) { load() }.value
            replay = loaded
            missing = loaded == nil
        }
    }

    private func log(_ replay: GameReplay) -> some View {
        List {
            Section {
                Text(verbatim: "Hra \(entry.game.id + 1)")
                    .font(.cinzel(20, relativeTo: .title3))
                    .foregroundStyle(Color.kartickyHeading)
                    .listRowBackground(Color.clear)
                Text(verbatim: result(replay))
                    .font(.subheadline.weight(.semibold))
                    .listRowBackground(Color.clear)
            }
            ForEach(replay.turns) { turn in
                Section {
                    if !turn.hands.isEmpty {
                        tableState(turn, replay: replay)
                    }
                    if turn.events.isEmpty {
                        Text("Nic nezahrál.").font(.footnote).foregroundStyle(Color.kartickyMuted)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(Array(turn.events.enumerated()), id: \.offset) { _, event in
                        Text(verbatim: line(event, turn: turn, replay: replay))
                            .font(.footnote)
                            .foregroundStyle(event.seat == 0 ? Color.kartickyHeading : Color.kartickyMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Tah \(turn.number) · \(name(turn.seat, replay))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(turn.seat == 0 ? Color.kartickyAccent : Color.kartickyHeading)
                        Text(verbatim: "Životy: " + lives(turn.lives, replay))
                            .font(.caption)
                            .foregroundStyle(Color.kartickyMuted)
                    }
                    .textCase(nil)
                }
            }
        }
        .listStyle(.plain)
    }

    /// Co měl každý hráč na začátku tahu v ruce a na stole (rozbalovací).
    private func tableState(_ turn: GameLogTurn, replay: GameReplay) -> some View {
        DisclosureGroup("Ruce a stůl") {
            ForEach(turn.hands.indices, id: \.self) { seat in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: seatTitle(seat, turn: turn, replay: replay))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(seat == 0 ? Color.kartickyAccent : Color.kartickyHeading)
                    Text(verbatim: "Ruka: " + listed(turn.hands[seat]))
                        .font(.caption)
                    if turn.boards.indices.contains(seat) {
                        Text(verbatim: "Stůl: " + listed(turn.boards[seat]))
                            .font(.caption)
                            .foregroundStyle(Color.kartickyMuted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .listRowBackground(Color.clear)
            }
        }
        .font(.footnote.weight(.semibold))
        .listRowBackground(Color.clear)
    }

    private func seatTitle(_ seat: Int, turn: GameLogTurn, replay: GameReplay) -> String {
        let lands = turn.lands.indices.contains(seat) ? " · země \(turn.lands[seat])" : ""
        return name(seat, replay) + lands
    }

    private func listed(_ cards: [String]) -> String {
        cards.isEmpty ? "nic" : cards.joined(separator: ", ")
    }

    private func name(_ seat: Int, _ replay: GameReplay) -> String {
        replay.players.indices.contains(seat) ? replay.players[seat] : "?"
    }

    private func lives(_ lives: [Int], _ replay: GameReplay) -> String {
        lives.enumerated().map { "\(name($0.offset, replay)) \(max(0, $0.element))" }.joined(separator: " · ")
    }

    /// Událost jiného hráče než toho, kdo je na tahu, dostane jméno (odpovědi, vyřazení).
    private func line(_ event: GameLogEvent, turn: GameLogTurn, replay: GameReplay) -> String {
        guard let seat = event.seat, seat != turn.seat else { return event.text }
        return "\(name(seat, replay)): \(event.text)"
    }

    private func result(_ replay: GameReplay) -> String {
        guard let winner = replay.winner else { return "Hra se do limitu tahů nerozhodla." }
        return winner == 0 ? "Vyhrál tvůj balíček \(name(0, replay))." : "Vyhrál \(name(winner, replay))."
    }
}

#if DEBUG
extension GameReplay {
    /// Ukázkový záznam pro náhledy a snapshoty.
    static var preview: GameReplay {
        GameReplay(
            players: ["Atraxa", "Riders of Rohan", "Mishra's Burnished Banner", "Draconic Dissent"],
            turns: [
                GameLogTurn(id: 0, number: 1, seat: 0, lives: [40, 40, 40, 40], events: [
                    GameLogEvent(seat: 0, text: "lízne Arcane Signet"),
                    GameLogEvent(seat: 0, text: "země Command Tower"),
                    GameLogEvent(seat: 0, text: "sesílá Sol Ring"),
                    GameLogEvent(seat: 0, text: "na bojiště přichází Sol Ring")
                ], hands: [
                    ["Command Tower", "Sol Ring", "Forest", "Arcane Signet", "Cultivate", "Swords to Plowshares", "Island"],
                    ["Plains", "Mountain", "Lightning Greaves", "Mentor of the Meek", "Boros Signet", "Swiftfoot Boots", "Plains"],
                    ["Island", "Counterspell", "Sol Ring", "Island", "Mountain", "Brainstorm", "Arcane Denial"],
                    ["Swamp", "Forest", "Cultivate", "Beast Within", "Evolving Wilds", "Llanowar Elves", "Swamp"]
                ], boards: [[], [], [], []], lands: [0, 0, 0, 0]),
                GameLogTurn(id: 1, number: 1, seat: 1, lives: [40, 40, 40, 40], events: [
                    GameLogEvent(seat: 1, text: "země Plains")
                ]),
                GameLogTurn(id: 2, number: 6, seat: 0, lives: [34, 31, 40, 22], events: [
                    GameLogEvent(seat: 0, text: "sesílá Atraxa, Praetors' Voice"),
                    GameLogEvent(seat: 2, text: "sesílá Counterspell"),
                    GameLogEvent(seat: 0, text: "kouzlo Atraxa, Praetors' Voice je zrušeno"),
                    GameLogEvent(seat: 0, text: "útočí: Deepglow Skate na Draconic Dissent"),
                    GameLogEvent(seat: 3, text: "dostává 5 zranění od Deepglow Skate"),
                    GameLogEvent(seat: 3, text: "vypadává ze hry (zranění v boji)")
                ])
            ],
            winner: 0, finalLives: [34, 0, 0, 0]
        )
    }
}

extension SimulatedGameEntry {
    static var samples: [SimulatedGameEntry] {
        let opponents = ["Riders of Rohan", "Mishra's Burnished Banner", "Draconic Dissent"]
        let games = [
            SimulatedGame(id: 0, seed: 1, opponents: opponents, won: true, draw: false, place: 1, turns: 11, loss: nil),
            SimulatedGame(id: 1, seed: 2, opponents: opponents, won: false, draw: false, place: 3, turns: 13, loss: .combat),
            SimulatedGame(id: 2, seed: 3, opponents: opponents, won: false, draw: false, place: 2, turns: 15, loss: .commanderDamage),
            SimulatedGame(id: 3, seed: 4, opponents: opponents, won: false, draw: true, place: 1, turns: 25, loss: nil)
        ]
        return games.map { game in SimulatedGameEntry(id: "\(game.id)", game: game) { .preview } }
    }
}

#Preview {
    SimulatedGamesSheet(entries: SimulatedGameEntry.samples)
}
#endif
