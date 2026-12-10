import SwiftUI

// Systémové seznamy (`List`, `Form`) ve fantasy povrchu: pozadí obrazovky se září, řádky
// v barvě zlacených panelů se zlatavými oddělovači, nadpisy sekcí jako `Ornament`
// a titulek navigační lišty v Cinzelu. Chování (swipe, výběr, přístupnost) zůstává systémové.

// MARK: - Řádky

/// Pozadí řádku seznamu v barvě zlaceného panelu (`#1D1610 → #130E0A`, ve světlém režimu pergamen).
public struct KartickyRowBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        let dark = scheme == .dark
        LinearGradient(
            colors: dark ? [Color(hex: 0x1F1812), Color(hex: 0x17110C)] : [Color(hex: 0xFFFBF1), Color(hex: 0xF9F0DC)],
            startPoint: .top, endPoint: .bottom
        )
    }
}

public extension View {
    /// Řádek seznamu jako zlacený panel: teplé pozadí a zlatavý oddělovač.
    /// Dává se na řádek, `ForEach` nebo obsah `Section`.
    func kartickyRow() -> some View {
        listRowBackground(KartickyRowBackground())
            .listRowSeparatorTint(Color(hex: 0xD9A653, opacity: 0.22))
    }

    /// Řádek bez pozadí (souhrn, tlačítko přes celou šířku, zlacený panel uvnitř seznamu).
    func kartickyClearRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// Seznam se sekcemi na pozadí obrazovky se září (místo systémového šedého).
    func kartickyList() -> some View {
        listStyle(.insetGrouped)
            .kartickyScreenBackground()
    }
}

// MARK: - Titulek v navigační liště

public extension View {
    /// Titulek obrazovky v navigační liště v Cinzelu (podobrazovky a listy).
    /// `navigationTitle` zůstává kvůli tlačítku Zpět a VoiceOveru.
    func kartickyNavigationTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { ToolbarTitle(title) }
            }
    }

    /// Titulek z dat (jméno edice, balíčku), nepřekládá se.
    func kartickyNavigationTitle(verbatim title: String) -> some View {
        navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: title)
                        .font(.cinzel(20, relativeTo: .headline))
                        .foregroundStyle(Color.kartickyHeading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}
