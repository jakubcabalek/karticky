import KartickyCore
import KartickyUI
import SwiftUI

/// Nastavení hry: nová hra (formát, počet hráčů, životy, pravidlo 21 zranění), jména a barvy
/// hráčů, den a noc, znovu od začátku a historie změn.
struct GameSetupSheet: View {
    @Environment(GameModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var format: GameFormat? = .commander
    @State private var players = 4
    @State private var life = 40
    @State private var commander = true
    @State private var names: [String: String] = [:]
    @State private var confirmRestart = false

    var body: some View {
        NavigationStack {
            Form {
                newGameSection
                playersSection
                tableSection
                historySection
            }
            .kartickyScreenBackground()
            .navigationTitle("Nastavení hry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { saveNames(); dismiss() } }
            }
            .onAppear(perform: loadDraft)
        }
    }

    private func loadDraft() {
        let game = model.game
        format = game.format
        players = game.players.count
        life = game.startingLife
        commander = game.commander
        names = Dictionary(uniqueKeysWithValues: game.players.map { ($0.id, $0.name) })
    }

    // MARK: - Nová hra

    @ViewBuilder
    private var newGameSection: some View {
        Section {
            Picker("Formát", selection: $format) {
                ForEach(GameFormat.allCases, id: \.self) { format in
                    Text(verbatim: format.label).tag(Optional(format))
                }
                Text("Vlastní").tag(GameFormat?.none)
            }
            .onChange(of: format) { _, format in
                guard let format else { return }
                life = format.startingLife
                commander = format.commanderDamage
            }
            Stepper(value: $players, in: 1...LifeGame.maxPlayers) {
                LabeledContent("Hráči", value: "\(players)")
            }
            Stepper(value: $life, in: 1...999) {
                LabeledContent("Počáteční životy", value: "\(life)")
            }
            .onChange(of: life) { _, life in
                if let current = format, current.startingLife != life { format = nil }
            }
            Toggle("21 zranění od velitele = prohra", isOn: $commander)
                .onChange(of: commander) { _, on in
                    if let current = format, current.commanderDamage != on { format = nil }
                }
        } header: {
            Text("Nová hra")
        }
        Section {
            Button {
                saveNames()
                model.newGame(players: players, startingLife: life, commander: commander, format: format)
                dismiss()
            } label: {
                Text("Začít novou hru").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(GoldButtonStyle())
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            Text("Commander 40 životů, Brawl 25 (bez pravidla 21 zranění), ostatní formáty 20. Jména, barvy a balíčky hráčů zůstanou.")
        }
    }

    // MARK: - Hráči

    private var playersSection: some View {
        Section {
            ForEach(model.game.players) { player in
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Jméno", text: nameBinding(player.id))
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(saveNames)
                    colorPicker(player)
                    SeatFields(
                        profileId: profileBinding(player.id),
                        name: nameBinding(player.id),
                        deck: deckBinding(player.id)
                    )
                    .font(.subheadline)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Hráči")
        } footer: {
            Text("Vyber, u kterého panelu sedíš ty a s jakým balíčkem hraješ. Na konci hry se výsledek zapíše do Statistik.")
        }
    }

    /// Kdo sedí u panelu (pro statistiky): mění se hned ve hře.
    private func profileBinding(_ id: String) -> Binding<String?> {
        Binding(
            get: { model.game.player(id)?.profileId },
            set: { value in model.change { $0.assign(id, profileId: value, deck: $0.player(id)?.deck) } }
        )
    }

    /// S jakým balíčkem hráč hraje (pro statistiky).
    private func deckBinding(_ id: String) -> Binding<MatchDeck?> {
        Binding(
            get: { model.game.player(id)?.deck },
            set: { value in model.change { $0.assign(id, profileId: $0.player(id)?.profileId, deck: value) } }
        )
    }

    private func nameBinding(_ id: String) -> Binding<String> {
        Binding(get: { names[id] ?? "" }, set: { names[id] = $0 })
    }

    private func saveNames() {
        model.change { game in
            for (id, name) in names { game.rename(id, to: name) }
        }
    }

    private func colorPicker(_ player: LifePlayer) -> some View {
        HStack(spacing: 10) {
            ForEach(PlayerColor.allCases, id: \.self) { color in
                Button {
                    model.change { $0.rename(player.id, to: player.name, color: color) }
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

    // MARK: - Stůl

    private var tableSection: some View {
        Section {
            Picker("Den a noc", selection: dayNightBinding) {
                Text("Ani jedno").tag(DayNight?.none)
                Text("Den").tag(Optional(DayNight.day))
                Text("Noc").tag(Optional(DayNight.night))
            }
            Button("Znovu od začátku", role: .destructive) { confirmRestart = true }
                .confirmationDialog("Začít znovu se stejnými hráči?", isPresented: $confirmRestart, titleVisibility: .visible) {
                    Button("Znovu od začátku", role: .destructive) {
                        model.restart()
                        dismiss()
                    }
                }
        } footer: {
            Text("Den a noc ukáže slunce nebo měsíc v ovládání hry, ťuknutím se přepíná.")
                + Text(" Jakmile je jednou den nebo noc, hra se už nevrátí k „ani jedno“.")
        }
    }

    private var dayNightBinding: Binding<DayNight?> {
        Binding(get: { model.game.dayNight }, set: { value in model.change { $0.dayNight = value } })
    }

    // MARK: - Historie

    private var historySection: some View {
        let game = model.game
        return Section {
            if game.history.isEmpty {
                Text("Zatím žádné změny.").foregroundStyle(Color.kartickyMuted)
            }
            ForEach(Array(game.history.prefix(30).enumerated()), id: \.offset) { _, change in
                HStack {
                    Text(verbatim: game.describe(change))
                    Spacer(minLength: 8)
                    if let date = parseISODate(change.at) {
                        Text(date, format: .dateTime.hour().minute()).foregroundStyle(Color.kartickyMuted).monospacedDigit()
                    }
                }
                .font(.subheadline)
            }
        } header: {
            Text("Historie")
        } footer: {
            if let start = parseISODate(game.startedAt) {
                Text("Hra začala \(start, format: .dateTime.day().month().hour().minute()).")
            }
        }
    }
}

#if DEBUG
#Preview {
    Color.black.sheet(isPresented: .constant(true)) {
        GameSetupSheet().environment(GameModel.preview()).environment(StatsModel.preview()).environment(AppModel.preview())
    }
}
#endif
