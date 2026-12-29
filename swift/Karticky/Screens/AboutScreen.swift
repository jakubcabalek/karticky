import KartickyUI
import SwiftUI

/// Veřejné stránky Kartiček: stejné adresy jsou i v App Store Connect (docs/app-store/).
enum KartickyLinks {
    static let privacy = URL(string: "https://karticky-9w4.pages.dev/soukromi")
    static let support = URL(string: "https://karticky-9w4.pages.dev/podpora")
}

/// O aplikaci (z Nastavení): verze, podpora, ochrana soukromí (Apple ji chce i v aplikaci),
/// prohlášení podle Fan Content Policy od Wizards a odkud jsou data a písmo.
struct AboutScreen: View {
    private struct Source: Identifiable {
        let name: String
        let purpose: LocalizedStringKey
        let address: String
        var id: String { name }
    }

    private static let sources = [
        Source(name: "Scryfall", purpose: "Karty, obrázky a ceny", address: "https://scryfall.com"),
        Source(name: "EDHREC", purpose: "Doporučení k balíčkům", address: "https://edhrec.com"),
        Source(name: "MTGJSON", purpose: "Složení boosterů", address: "https://mtgjson.com"),
        Source(name: "ČNB", purpose: "Kurz koruny", address: "https://www.cnb.cz")
    ]

    /// Znění předepisuje Fan Content Policy, proto se nepřekládá.
    static let fanContentNotice =
        "Kartičky is unofficial Fan Content permitted under the Fan Content Policy. Not approved/endorsed by Wizards. "
            + "Portions of the materials used are property of Wizards of the Coast. ©Wizards of the Coast LLC."

    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }

    /// V testech pevná, ať se snímek nemění s každým buildem.
    var version = Self.version

    var body: some View {
        List {
            ScreenHeader("O aplikaci", lore: "Kartičky pro hráče Magicu", compact: true)
                .kartickyHeaderRow()

            Section {
                LabeledContent("Verze") { Text(verbatim: version) }
                link("Podpora a kontakt", systemImage: "questionmark.bubble", to: KartickyLinks.support)
                link("Ochrana soukromí", systemImage: "hand.raised", to: KartickyLinks.privacy)
            }
            .kartickyRow()

            Section {
                Text(verbatim: Self.fanContentNotice)
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .environment(\.locale, Locale(identifier: "en"))
            } header: {
                Ornament("Magic: The Gathering")
            } footer: {
                Text("Kartičky jsou neoficiální aplikace od fanouška. Se společností Wizards of the Coast nejsou nijak spojené.")
            }
            .kartickyRow()

            Section {
                ForEach(Self.sources) { source in
                    if let url = URL(string: source.address) {
                        Link(destination: url) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: source.name).foregroundStyle(Color.kartickyHeading)
                                Text(source.purpose).font(.footnote).foregroundStyle(Color.kartickyMuted)
                            }
                        }
                    }
                }
            } header: {
                Ornament("Odkud jsou data")
            } footer: {
                Text("Žádná z těchto služeb Kartičky neprovozuje ani neschvaluje.")
            }
            .kartickyRow()

            Section {
                Text(verbatim: "Bricolage Grotesque © The Bricolage Grotesque Project Authors, SIL Open Font License 1.1")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                Text(verbatim: "supabase-swift © Supabase, MIT License")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
            } header: {
                Ornament("Licence")
            }
            .kartickyRow()
        }
        .kartickyList()
        .kartickyNavigationTitle("O aplikaci")
    }

    @ViewBuilder
    private func link(_ title: LocalizedStringKey, systemImage: String, to url: URL?) -> some View {
        if let url {
            Link(destination: url) { Label(title, systemImage: systemImage) }
        }
    }
}

#if DEBUG
#Preview("O aplikaci") {
    NavigationStack { AboutScreen() }
}
#endif
