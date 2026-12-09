import SwiftUI

/// Titulek obrazovky uprostřed navigační lišty (Chci, Hodnota pokladu): Cinzel, zlatavá barva nadpisu.
public struct ToolbarTitle: View {
    let title: LocalizedStringKey

    public init(_ title: LocalizedStringKey) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(.cinzel(20, relativeTo: .headline))
            .foregroundStyle(Color.kartickyHeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Velká částka pokladu („1 234,50 €“): Cinzel s číslicemi stejné šířky, na jeden řádek;
/// při velkém písmu se raději zmenší, než aby se zalomila.
public struct TreasureAmount: View {
    let text: String
    let size: CGFloat

    public init(_ text: String, size: CGFloat) {
        self.text = text
        self.size = size
    }

    public var body: some View {
        Text(verbatim: text)
            .font(.cinzel(size, relativeTo: .largeTitle))
            .monospacedDigit()
            .foregroundStyle(Color.kartickyHeading)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
    }
}
