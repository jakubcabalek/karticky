import KartickyUI
import SwiftUI

/// Erb vpravo nahoře na všech čtyřech hlavních záložkách: otevře Nastavení (účet, měna cen).
/// Dřív byl jen ve Sbírce, takže z Balíčků, Hry a Hledání se k nastavení nedalo dostat.
struct ProfileButton: View {
    @State private var showsSettings = false

    var body: some View {
        Button { showsSettings = true } label: { Crest() }
            .buttonStyle(.plain)
            .accessibilityLabel("Profil a nastavení")
            .sheet(isPresented: $showsSettings) { SettingsScreen() }
    }
}
