import SwiftUI

/// Titulek obrazovky uprostřed navigační lišty (Chci, Hodnota pokladu): titulkové písmo.
public struct ToolbarTitle: View {
    let title: LocalizedStringKey

    public init(_ title: LocalizedStringKey) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(.display(19, relativeTo: .headline))
            .foregroundStyle(Color.kartickyHeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Velká částka pokladu („1 234,50 €“): titulkové písmo s číslicemi stejné šířky, na jeden řádek;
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
            .font(.display(size, relativeTo: .largeTitle))
            .tracking(-size * 0.025)
            .monospacedDigit()
            .foregroundStyle(Color.kartickyHeading)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
    }
}
