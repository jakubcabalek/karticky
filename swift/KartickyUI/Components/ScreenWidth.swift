import SwiftUI

// Velký displej (iPad): obsah se neroztahuje od kraje ke kraji, pozadí ano.
// Na telefonu se nic z toho neprojeví, displej je užší než nejmenší mez.

/// Jak široký smí být obsah obrazovky. Zbytek displeje jsou okraje, ve kterých jde taky posouvat.
public enum ScreenWidth: CGFloat, Sendable {
    /// Seznamy, formuláře a text: delší řádek se špatně čte.
    case readable = 720
    /// Rozcestník se dvěma sloupci panelů.
    case medium = 980
    /// Mřížky karet a obrazovky se dvěma sloupci (`SidePaneLayout`).
    case wide = 1240
}

/// Odsazení jako bezpečná oblast: platí stejně pro `ScrollView`, `List` i `Form` a nedědí se do listů.
struct ScreenWidthModifier: ViewModifier {
    let width: ScreenWidth
    @State private var inset: CGFloat = 0

    func body(content: Content) -> some View {
        let limit = width.rawValue
        content
            .safeAreaPadding(.horizontal, inset)
            .onGeometryChange(for: CGFloat.self) { proxy in
                max(0, ((proxy.size.width - limit) / 2).rounded(.down))
            } action: { inset = $0 }
    }
}

/// Detail na velkém displeji: vlevo to hlavní (karta, hlavička balíčku), vpravo obsah. Když je obsah
/// delší než displej, levý sloupec při posouvání zůstává na místě. Na užší ploše jde všechno pod sebe.
public struct SidePaneLayout<Side: View, Main: View>: View {
    private let side: Side
    private let main: Main
    @State private var isWide = false

    /// Od téhle šířky obsahu se vejdou dva sloupce.
    private static var threshold: CGFloat { 800 }

    public init(@ViewBuilder side: () -> Side, @ViewBuilder main: () -> Main) {
        self.side = side()
        self.main = main()
    }

    public var body: some View {
        // Stejné podstromy v obou rozloženích: otočení iPadu nezahodí stav (spočítanou simulaci).
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
        layout {
            VStack(alignment: .leading, spacing: 18) { side }
                .frame(width: isWide ? 340 : nil)
                .modifier(PinnedColumn(pins: isWide))
            VStack(alignment: .leading, spacing: 18) { main }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.threshold } action: { isWide = $0 }
    }
}

/// Sloupec, který při posouvání zůstává nahoře na displeji.
private struct PinnedColumn: ViewModifier {
    let pins: Bool

    /// Telefon sloupce nemá a samotný `visualEffect` by mu text posunul o bod displeje. Rozhoduje zařízení,
    /// ne šířka: větev se tak za běhu nezmění a otočení iPadu nezahodí stav sloupce.
    private static let isPad = UIDevice.current.userInterfaceIdiom == .pad

    func body(content: Content) -> some View {
        if Self.isPad {
            let pins = pins
            content.visualEffect { content, proxy in content.offset(y: pins ? Self.offset(proxy) : 0) }
        } else {
            content
        }
    }

    /// O kolik sloupec posunout, aby zůstal nahoře. Vyšší než displej se posouvá s obsahem, jinak by
    /// na jeho spodek nešlo dojet.
    private nonisolated static func offset(_ proxy: GeometryProxy) -> CGFloat {
        guard let visible = proxy.bounds(of: .scrollView(axis: .vertical)), proxy.size.height <= visible.height else { return 0 }
        return max(0, visible.minY)
    }
}
