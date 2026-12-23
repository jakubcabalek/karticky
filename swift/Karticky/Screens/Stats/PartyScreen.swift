import KartickyCore
import KartickyUI
import SwiftUI

/// Parta: moje jméno, telefony kamarádů v okolí a spárovaní kamarádi. Když mají oba otevřenou
/// Partu, telefony se najdou; nového kamaráda spáruješ ťuknutím, on to potvrdí. Se spárovaným
/// se hry vymění samy. Bez účtu a internetu, jen Bluetooth a Wi-Fi.
struct PartyScreen: View {
    @Environment(StatsModel.self) private var stats
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var nearby = NearbyParty()
    @State private var name = ""
    @State private var removing: Friend?

    var body: some View {
        NavigationStack {
            Form {
                ScreenHeader("Parta", lore: "Tví spoluhráči u stolu", compact: true)
                    .kartickyHeaderRow()
                Section {
                    TextField("Tvoje jméno", text: $name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit { stats.rename(to: name) }
                } header: {
                    Ornament("Ty")
                } footer: {
                    Text("Pod tímhle jménem tě uvidí kamarádi a budeš v jejich statistikách.")
                }
                .kartickyRow()

                nearbySection.kartickyRow()
                friendsSection.kartickyRow()
            }
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle("Parta")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") {
                        stats.rename(to: name)
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = stats.profile.name
                nearby.start(stats: stats) { [model] in model.library.decks }
            }
            .onDisappear {
                stats.rename(to: name)
                nearby.stop()
            }
            .alert(
                Text("Spárovat s \(nearby.invitation?.name ?? "")?"),
                isPresented: Binding(get: { nearby.invitation != nil }, set: { if !$0 { nearby.answerInvitation(false) } })
            ) {
                Button("Spárovat") { nearby.answerInvitation(true) }
                Button("Ne", role: .cancel) { nearby.answerInvitation(false) }
            } message: {
                Text("Uvidíte navzájem svoje balíčky a hry, které jste hráli spolu.")
            }
            .confirmationDialog(
                Text("Odebrat \(removing?.profile.name ?? "")?"),
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                titleVisibility: .visible, presenting: removing
            ) { friend in
                Button("Odebrat z party", role: .destructive) { stats.removeFriend(friend.id) }
            } message: { _ in
                Text("Společné hry ve statistikách zůstanou.")
            }
        }
    }

    // MARK: - V okolí

    private var nearbySection: some View {
        Section {
            if nearby.peers.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Hledám telefony s Kartičkami…").foregroundStyle(Color.kartickyMuted)
                }
            }
            ForEach(nearby.peers) { peer in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: peer.name.isEmpty ? String(localized: "Kartičky") : peer.name).font(.headline)
                        Text(verbatim: status(peer)).font(.caption).foregroundStyle(Color.kartickyMuted)
                    }
                    Spacer(minLength: 8)
                    switch peer.state {
                    case .connecting:
                        ProgressView()
                    case .synced:
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.kartickyPositive)
                    case .nearby, .failed:
                        Button(nearby.isFriend(peer.id) ? "Synchronizovat" : "Spárovat") { nearby.connect(peer.id) }
                            .buttonStyle(GoldButtonStyle(cornerRadius: 16, horizontalPadding: 12))
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Ornament("V okolí")
        } footer: {
            Text("Kamarád musí mít Kartičky otevřené taky na Partě. Telefony se spojí přes Bluetooth a Wi-Fi, bez internetu a bez účtu.")
        }
    }

    private func status(_ peer: NearbyParty.Peer) -> String {
        switch peer.state {
        case .nearby:
            if nearby.isFriend(peer.id) {
                String(localized: "Kamarád, připraven k synchronizaci")
            } else {
                String(localized: "Ještě nespárovaný")
            }
        case .connecting: String(localized: "Spojuji…")
        case .synced(let changed):
            if changed == 0 {
                String(localized: "Hotovo, nic nového")
            } else {
                String(localized: "Hotovo, nové nebo změněné hry: \(changed)")
            }
        case .failed: String(localized: "Nepovedlo se, zkus to znovu")
        }
    }

    // MARK: - Kamarádi

    private var friendsSection: some View {
        Section {
            if stats.friends.isEmpty {
                Text("Zatím nikdo. Spáruj se s kamarádem, až budete spolu.").foregroundStyle(Color.kartickyMuted)
            }
            ForEach(stats.friends) { friend in
                let together = stats.matches.filter { $0.includes([stats.profile.playerKey, friend.profile.playerKey]) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: friend.profile.name).font(.headline)
                    Text(verbatim: friendLine(friend, games: together.count))
                        .font(.caption)
                        .foregroundStyle(Color.kartickyMuted)
                }
                .swipeActions {
                    Button("Odebrat", role: .destructive) { removing = friend }
                }
            }
        } header: {
            Ornament("Kamarádi")
        } footer: {
            Text("Ve Hře pak u panelu vybereš kamaráda a jeho balíček. Výsledek se mu při synchronizaci objeví v jeho statistikách.")
                + Text(" Telefony si vymění i karty v balíčcích, aby šly spočítat kurzy stolu.")
        }
    }

    private func friendLine(_ friend: Friend, games: Int) -> String {
        var parts = [String(localized: "Společně \(gamesCount(games))"), String(localized: "balíčky: \(friend.decks.count)")]
        if let date = friend.lastSyncAt.flatMap(parseISODate) {
            parts.append(String(localized: "naposledy \(date.formatted(.dateTime.day().month()))"))
        }
        return parts.joined(separator: " · ")
    }
}

#if DEBUG
#Preview {
    Color.black.sheet(isPresented: .constant(true)) {
        PartyScreen().environment(StatsModel.preview()).environment(AppModel.preview())
    }
}
#endif
