import KartickyCore
import KartickyUI
import SwiftUI

/// Ruční zápis hry (hráli jste bez počítadla): kdy, formát, kdo hrál s čím a kdo vyhrál.
struct RecordMatchSheet: View {
    @Environment(StatsModel.self) private var stats
    @Environment(\.dismiss) private var dismiss

    struct SeatDraft: Identifiable {
        let id = UUID()
        var name = ""
        var profileId: String?
        var deck: MatchDeck?
    }

    @State private var date: Date

    /// `date` je výchozí čas hry; snímky obrazovek posílají pevný, ať nezávisí na hodinách.
    init(date: Date = Date()) {
        _date = State(initialValue: date)
    }
    @State private var format: GameFormat = .commander
    @State private var seats: [SeatDraft] = []
    @State private var winner: UUID?
    /// Jména po otevření: podle nich se pozná, jestli je zápis rozepsaný.
    @State private var initialNames: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                ScreenHeader("Zapsat hru", lore: "Jak bitva dopadla", compact: true)
                    .kartickyHeaderRow()
                Section {
                    // Výběr data si drží šířku podle dneška, i když ukazuje jiný den. Zarovnaný doprava stojí
                    // vždy na stejném místě, i s velkým písmem, kdy je pod popiskem.
                    LabeledContent("Kdy") {
                        DatePicker("Kdy", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    Picker("Formát", selection: $format) {
                        ForEach(GameFormat.allCases, id: \.self) { format in
                            Text(verbatim: format.label).tag(format)
                        }
                    }
                }
                .kartickyRow()
                ForEach($seats) { $seat in
                    Section {
                        if seat.profileId == nil {
                            TextField("Jméno", text: $seat.name)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                        }
                        SeatFields(profileId: $seat.profileId, name: $seat.name, deck: $seat.deck)
                        Toggle("Vyhrál", isOn: Binding(get: { winner == seat.id }, set: { if $0 { winner = seat.id } }))
                    } header: {
                        HStack {
                            Ornament(verbatim: seat.name.isEmpty ? String(localized: "Hráč") : seat.name)
                            if seats.count > 2 {
                                Button("Odebrat", role: .destructive) { remove(seat.id) }
                                    .font(.caption)
                                    .textCase(nil)
                            }
                        }
                    }
                    .kartickyRow()
                }
                Section {
                    Button("Přidat hráče", systemImage: "person.badge.plus") { seats.append(SeatDraft()) }
                        .disabled(seats.count >= LifeGame.maxPlayers)
                }
                .kartickyRow()
            }
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle("Zapsat hru")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zrušit") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uložit") {
                        save()
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .onAppear(perform: prepare)
            // Rozepsaná hra nezmizí omylem stažením listu, jen přes Zrušit.
            .interactiveDismissDisabled(winner != nil || seats.map(\.name) != initialNames)
        }
    }

    private var canSave: Bool {
        winner != nil && seats.count >= 2 && seats.allSatisfy { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Já a první kamarád (nebo host) jako výchozí dvojice.
    private func prepare() {
        guard seats.isEmpty else { return }
        var me = SeatDraft(name: stats.myName, profileId: stats.profile.id)
        me.deck = stats.myStats.decks.first?.deck
        var other = SeatDraft()
        if let friend = stats.friends.first {
            other.name = friend.profile.name
            other.profileId = friend.id
        }
        seats = [me, other]
        initialNames = seats.map(\.name)
    }

    private func remove(_ id: UUID) {
        seats.removeAll { $0.id == id }
        if winner == id { winner = nil }
    }

    private func save() {
        let now = stats.now
        let playedAt = isoString(date)
        let match = MatchRecord(
            id: "manual-\(UUID().uuidString.lowercased())", playedAt: playedAt, format: format.rawValue,
            seats: seats.map { seat in
                MatchSeat(
                    name: seat.name.trimmingCharacters(in: .whitespacesAndNewlines), profileId: seat.profileId, deck: seat.deck,
                    won: seat.id == winner
                )
            },
            recordedBy: stats.profile.id, updatedAt: now
        )
        stats.save(match)
    }
}

#if DEBUG
#Preview {
    Color.black.sheet(isPresented: .constant(true)) {
        RecordMatchSheet().environment(StatsModel.preview()).environment(AppModel.preview())
    }
}
#endif
