import KartickyCore
import KartickyUI
import SwiftUI

/// Kdo u panelu sedí a s jakým balíčkem hraje: já (moje balíčky z knihovny), spárovaný kamarád
/// (jeho balíčky ze synchronizace), nebo host bez aplikace (balíček jen jménem).
/// Používá nastavení Hry i ruční zápis hry.
struct SeatFields: View {
    @Binding var profileId: String?
    @Binding var name: String
    @Binding var deck: MatchDeck?
    @Environment(StatsModel.self) private var stats
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var deckName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                Button { choose(stats.profile.id, name: stats.myName) } label: {
                    Label(
                        String(localized: "Já (\(stats.myName))"),
                        systemImage: profileId == stats.profile.id ? "checkmark" : "person.fill"
                    )
                }
                ForEach(stats.friends) { friend in
                    Button { choose(friend.id, name: friend.profile.name) } label: {
                        Label(friend.profile.name, systemImage: profileId == friend.id ? "checkmark" : "person.2")
                    }
                }
                Button { choose(nil, name: name) } label: {
                    Label("Host bez aplikace", systemImage: profileId == nil ? "checkmark" : "person.crop.circle.dashed")
                }
            } label: {
                row(title: "Hraje", value: who, systemImage: "person")
            }

            Menu {
                if !decks.isEmpty {
                    ForEach(decks, id: \.key) { option in
                        Button {
                            deck = option
                            deckName = ""
                        } label: {
                            Label(
                                option.name,
                                systemImage: deck?.key == option.key ? "checkmark" : "rectangle.portrait.on.rectangle.portrait"
                            )
                        }
                    }
                    Divider()
                }
                Button("Bez balíčku") { deck = nil }
            } label: {
                row(
                    title: "Balíček", value: deck?.name ?? String(localized: "nevybráno"),
                    systemImage: "rectangle.portrait.on.rectangle.portrait"
                )
            }

            if profileId == nil || decks.isEmpty {
                TextField("Jiný balíček (jméno)", text: $deckName)
                    .submitLabel(.done)
                    .onSubmit(applyDeckName)
                    .onChange(of: deckName) { _, _ in applyDeckName() }
            }
        }
        .onAppear { deckName = deck?.id == nil ? deck?.name ?? "" : "" }
    }

    private var who: String {
        if profileId == stats.profile.id { return String(localized: "Já (\(stats.myName))") }
        if let friend = stats.friends.first(where: { $0.id == profileId }) { return friend.profile.name }
        return String(localized: "Host")
    }

    /// Balíčky na výběr: moje z knihovny (fyzické první), nebo kamarádovy ze synchronizace.
    private var decks: [MatchDeck] {
        if profileId == stats.profile.id {
            return model.library.decks
                .sorted { ($0.kind == .physical ? 0 : 1, $0.name) < ($1.kind == .physical ? 0 : 1, $1.name) }
                .map(MatchDeck.init(deck:))
        }
        return stats.friends.first { $0.id == profileId }?.decks ?? []
    }

    private func choose(_ id: String?, name newName: String) {
        if id != profileId { deck = nil }
        profileId = id
        if id != nil { name = newName }
    }

    private func applyDeckName() {
        let trimmed = deckName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if deck?.id == nil { deck = nil }
        } else {
            deck = MatchDeck(name: trimmed)
        }
    }

    private func row(title: LocalizedStringKey, value: String, systemImage: String) -> some View {
        // Při velkém písmu hodnota pod popiskem, ať se „Hraje“ nelámalo po písmenech.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        return layout {
            Label(title, systemImage: systemImage).foregroundStyle(Color.kartickyHeading)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack {
                Text(verbatim: value).foregroundStyle(Color.kartickyAccent).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.kartickyMuted)
            }
        }
        .contentShape(Rectangle())
    }
}
