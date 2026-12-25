import KartickyCore
import KartickyUI
import SwiftUI

/// Hráč v přehledu Nastavení hry: barva panelu, jméno, a jestli jsem to já a s čím hraje.
struct PlayerSetupRow: View {
    let player: LifePlayer
    let isMe: Bool

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(LinearGradient(colors: player.color.lifeGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: player.name).font(.headline).foregroundStyle(Color.kartickyHeading)
                Text(verbatim: detail).font(.subheadline).foregroundStyle(Color.kartickyMuted)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let deck = player.deck?.name ?? player.commanderName ?? String(localized: "bez balíčku")
        return isMe ? String(localized: "To jsi ty · \(deck)") : deck
    }
}

/// Jeden hráč u stolu: kdo to je, s jakým balíčkem hraje a jak vypadá jeho panel. Všechno platí hned.
struct PlayerSetupScreen: View {
    let playerId: String
    @Environment(GameModel.self) private var model
    @Environment(StatsModel.self) private var stats
    @Environment(AppModel.self) private var library
    @State private var name = ""

    var body: some View {
        Form {
            if let player = model.game.player(playerId) {
                ScreenHeader(verbatim: player.name, compact: true).kartickyHeaderRow()
                personSection(player)
                deckSection(player)
                panelSection(player)
            }
        }
        .kartickyScreenBackground()
        .kartickyDismissesKeyboard()
        .kartickyNavigationTitle("Hráč")
        .onAppear { name = model.game.player(playerId)?.name ?? "" }
        // Prázdné jméno se neuloží, na panelu zůstane to předchozí.
        .onChange(of: name) { _, name in model.change { $0.rename(playerId, to: name) } }
    }

    // MARK: - Kdo to je

    private func personSection(_ player: LifePlayer) -> some View {
        let selected = stats.seatPerson(player.profileId)
        return Section {
            ForEach(stats.seatPeople) { person in
                Button { choose(person) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: person.title).foregroundStyle(Color.kartickyHeading)
                            Text(verbatim: person.detail).font(.subheadline).foregroundStyle(Color.kartickyMuted)
                        }
                        Spacer(minLength: 8)
                        if person == selected {
                            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.kartickyAccent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(person == selected ? .isSelected : [])
            }
            LabeledContent("Jméno") {
                TextField("Jméno", text: $name)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
            }
        } header: {
            Ornament("Kdo to je")
        }
        .kartickyRow()
    }

    private func choose(_ person: SeatPerson) {
        guard let player = model.game.player(playerId), person.profileId != player.profileId else { return }
        // Každý sedí jen u jednoho panelu: ten předchozí se vrátí na „Hráč 2“ bez balíčku.
        let previous = model.game.players.first { person.profileId != nil && $0.profileId == person.profileId }
        model.change { game in
            if let previous {
                game.assign(previous.id, profileId: nil, deck: nil)
                game.rename(previous.id, to: defaultName(previous.id))
            }
            game.assign(playerId, profileId: person.profileId, deck: nil)
        }
        name = person.name ?? defaultName(playerId)
    }

    private func defaultName(_ id: String) -> String {
        let number = (model.game.players.firstIndex { $0.id == id } ?? 0) + 1
        return String(localized: "Hráč \(number)")
    }

    // MARK: - Balíček

    private func deckSection(_ player: LifePlayer) -> some View {
        Section {
            SeatDeckFields(profileId: player.profileId, deck: Binding(get: { player.deck }, set: setDeck))
        } header: {
            Ornament("S čím hraje")
        }
        .kartickyRow()
    }

    private func setDeck(_ deck: MatchDeck?) {
        // Můj balíček s velitelem: velitel se rovnou dá na panel (ilustrace a barva).
        let commander = deck?.id.flatMap { id in library.library.decks.first { $0.id == id } }?.commander.first?.card
        model.change { game in
            game.assign(playerId, profileId: game.player(playerId)?.profileId, deck: deck)
            if let commander { Self.setCommander(commander, for: playerId, in: &game) }
        }
    }

    // MARK: - Panel

    private func panelSection(_ player: LifePlayer) -> some View {
        Section {
            commanderPicker(player)
            colorPicker(player)
        } header: {
            Ornament("Vzhled panelu")
        } footer: {
            Text("Ilustrace velitele bude na pozadí panelu a barva se nastaví podle něj.")
        }
        .kartickyRow()
    }

    /// Velitelé z balíčků a legendární bytosti ze sbírky, každý jednou.
    private var commanders: [CardPrinting] {
        let fromDecks = library.library.decks.flatMap { $0.commander.map(\.card) }
        let legends = library.library.collection.map(\.card).filter {
            $0.typeLine.contains("Legendary") && $0.typeLine.contains("Creature")
        }
        var seen = Set<String>()
        return (fromDecks + legends.sorted { $0.name < $1.name }).filter { seen.insert($0.name).inserted }
    }

    private static func setCommander(_ card: CardPrinting, for playerId: String, in game: inout LifeGame) {
        game.setCommander(
            playerId, name: card.name, image: card.imageNormal?.absoluteString,
            color: playerColor(forIdentity: card.colorIdentity)
        )
    }

    private func commanderPicker(_ player: LifePlayer) -> some View {
        Menu {
            Button("Bez velitele") {
                model.change { $0.setCommander(playerId, name: nil, image: nil, color: nil) }
            }
            ForEach(commanders, id: \.name) { card in
                Button(card.name) { model.change { Self.setCommander(card, for: playerId, in: &$0) } }
            }
        } label: {
            LabeledContent {
                Text(verbatim: player.commanderName ?? String(localized: "Vybrat")).foregroundStyle(Color.kartickyAccent)
            } label: {
                Text("Velitel").foregroundStyle(Color.kartickyHeading)
            }
        }
        .disabled(commanders.isEmpty && player.commanderName == nil)
    }

    private func colorPicker(_ player: LifePlayer) -> some View {
        HStack(spacing: 10) {
            ForEach(PlayerColor.allCases, id: \.self) { color in
                Button {
                    model.change { $0.rename(playerId, to: player.name, color: color) }
                } label: {
                    Circle()
                        .fill(LinearGradient(colors: color.lifeGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 30, height: 30)
                        .overlay {
                            Circle().strokeBorder(Color.kartickyAccent, lineWidth: player.color == color ? 3 : 0).padding(-4)
                        }
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: color.label))
                .accessibilityAddTraits(player.color == color ? .isSelected : [])
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack { PlayerSetupScreen(playerId: "p1") }
        .environment(GameModel.preview()).environment(StatsModel.preview()).environment(AppModel.preview())
}
#endif
