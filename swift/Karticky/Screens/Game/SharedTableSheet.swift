import KartickyCore
import KartickyUI
import SwiftUI

/// Sdílet stůl: víc telefonů u jednoho stolu ukazuje stejné počítadlo. Jeden stůl založí,
/// ostatní se k němu připojí; změna na kterémkoli telefonu se ukáže všem.
struct SharedTableSheet: View {
    @Environment(GameModel.self) private var model
    @Environment(StatsModel.self) private var stats
    @Environment(SharedTable.self) private var table
    @Environment(\.dismiss) private var dismiss
    @State private var joining: SharedTable.NearbyTable?
    @State private var confirmLeave = false

    var body: some View {
        NavigationStack {
            Form {
                ScreenHeader("Sdílet stůl", lore: "Jedno počítadlo na všech telefonech", compact: true)
                    .kartickyHeaderRow()
                switch table.role {
                case .off:
                    hostSection.kartickyRow()
                    nearbySection.kartickyRow()
                case .hosting:
                    hostingSection.kartickyRow()
                    seatSection.kartickyRow()
                case let .joining(_, name), let .joined(_, name):
                    joinedSection(name: name).kartickyRow()
                    seatSection.kartickyRow()
                }
            }
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Sdílet stůl")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } }
            }
            .onAppear {
                if table.role == .off { table.startBrowsing(game: model, name: stats.sharedName) }
            }
            .onDisappear { table.stopBrowsingIfIdle() }
            .confirmationDialog(
                Text("Připojit se ke stolu \(joining.map(tableName) ?? "")?"),
                isPresented: Binding(get: { joining != nil }, set: { if !$0 { joining = nil } }),
                titleVisibility: .visible, presenting: joining
            ) { nearby in
                Button("Připojit") { table.join(nearby, game: model, name: stats.sharedName, profile: stats.profile.id) }
            } message: { _ in
                Text("Rozehraná hra na tomhle telefonu se nahradí hrou ze stolu.")
            }
            .confirmationDialog(
                Text(table.role == .hosting ? "Zavřít stůl?" : "Odpojit se od stolu?"),
                isPresented: $confirmLeave, titleVisibility: .visible
            ) {
                Button(table.role == .hosting ? "Zavřít stůl" : "Odpojit", role: .destructive) { table.leave() }
            } message: {
                Text("Hra na tomhle telefonu zůstane, jak je, dál se počítá jen tady.")
            }
        }
    }

    private func tableName(_ nearby: SharedTable.NearbyTable) -> String {
        nearby.name.isEmpty ? String(localized: "Kartičky") : nearby.name
    }

    // MARK: - Nepřipojený telefon

    private var hostSection: some View {
        Section {
            Button {
                table.hostTable(game: model, name: stats.sharedName, profile: stats.profile.id)
            } label: {
                Label("Založit stůl", systemImage: "person.3.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
            }
            .buttonStyle(GoldButtonStyle(cornerRadius: 16, horizontalPadding: 12))
            .listRowBackground(Color.clear)
        } footer: {
            Text("Ostatní u stolu pak v Kartičkách otevřou Hru → Sdílet stůl a připojí se. Platí hra, která je teď na tomhle telefonu.")
        }
    }

    private var nearbySection: some View {
        Section {
            if table.tables.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Hledám stoly v okolí…").foregroundStyle(Color.kartickyMuted)
                }
            }
            ForEach(table.tables) { nearby in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: tableName(nearby)).font(.headline)
                        if nearby.players > 0 {
                            Text("Hráčů: \(nearby.players)").font(.caption).foregroundStyle(Color.kartickyMuted)
                        }
                    }
                    Spacer(minLength: 8)
                    Button("Připojit") { joining = nearby }
                        .buttonStyle(GoldButtonStyle(cornerRadius: 16, horizontalPadding: 12))
                }
                .padding(.vertical, 2)
            }
        } header: {
            Ornament("Stoly v okolí")
        } footer: {
            Text("Telefony se spojí přes Bluetooth a Wi-Fi, bez internetu a bez účtu.")
        }
    }

    // MARK: - Stůl běží

    private var hostingSection: some View {
        Section {
            Label("Stůl je otevřený", systemImage: "dot.radiowaves.left.and.right")
                .foregroundStyle(Color.kartickyPositive)
            if table.guests.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Čekám, až se někdo připojí…").foregroundStyle(Color.kartickyMuted)
                }
            }
            ForEach(table.guests.sorted { $0.value < $1.value }, id: \.key) { _, name in
                Label {
                    Text(verbatim: name.isEmpty ? String(localized: "Kartičky") : name)
                } icon: {
                    Image(systemName: "iphone").foregroundStyle(Color.kartickyPositive)
                }
            }
            Button("Zavřít stůl", role: .destructive) { confirmLeave = true }
        } header: {
            Ornament("Tvůj stůl")
        } footer: {
            Text("Ťuknutí na kterémkoli připojeném telefonu se ukáže všem. Stůl zůstane otevřený, i když Hru zavřeš.")
        }
    }

    // MARK: - Kde sedím

    /// Který panel je můj: na tomhle telefonu bude dole. Zapíše se i do hry (statistiky), takže to
    /// vidí ostatní telefony a nikdo jiný ten panel už nemá.
    private var seatSection: some View {
        Section {
            ForEach(model.game.players) { player in
                let isMine = player.profileId == stats.profile.id
                Button {
                    model.change { $0.assign(player.id, profileId: stats.profile.id, deck: player.deck) }
                } label: {
                    HStack {
                        Text(verbatim: player.name).foregroundStyle(Color.primary)
                        Spacer(minLength: 8)
                        if isMine {
                            Image(systemName: "checkmark").foregroundStyle(Color.kartickyPositive)
                        } else if player.profileId != nil {
                            Text("Obsazeno").font(.caption).foregroundStyle(Color.kartickyMuted)
                        }
                    }
                }
                .accessibilityAddTraits(isMine ? .isSelected : [])
            }
        } header: {
            Ornament("Kde sedíš")
        } footer: {
            Text("""
                Tvůj panel je na tomhle telefonu dole a nic není vzhůru nohama, ostatní po směru hry nad ním. \
                Po připojení si telefon sedne na volné místo sám, tady ho můžeš změnit.
                """)
        }
    }

    private func joinedSection(name: String) -> some View {
        Section {
            if case .joined = table.role {
                Label("Připojeno", systemImage: "checkmark.circle.fill").foregroundStyle(Color.kartickyPositive)
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Připojuji se…").foregroundStyle(Color.kartickyMuted)
                }
            }
            Button("Odpojit", role: .destructive) { confirmLeave = true }
        } header: {
            Ornament("Stůl \(name.isEmpty ? String(localized: "Kartičky") : name)")
        } footer: {
            Text("Když se spojení přeruší, telefon se připojí znovu sám a změny z mezidobí se započítají.")
        }
    }
}
