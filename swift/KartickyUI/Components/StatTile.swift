import SwiftUI

/// Dlaždice s velkým číslem v titulkovém písmu a popiskem pod ním (Balíček, Statistiky, Draft, zkušební ruka).
public struct StatTile<Detail: View>: View {
    let value: Text
    var tint: Color = .kartickyHeading
    @ViewBuilder let detail: Detail

    public init(value: Text, tint: Color = .kartickyHeading, @ViewBuilder detail: () -> Detail) {
        self.value = value
        self.tint = tint
        self.detail = detail()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            value
                .font(.display(22, relativeTo: .title3))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            detail
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.kartickyMuted)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 72, maxHeight: .infinity, alignment: .leading)
        .gildedPanel(cornerRadius: 16)
        .accessibilityElement(children: .combine)
    }
}

public extension StatTile where Detail == Text {
    init(value: Text, label: Text, tint: Color = .kartickyHeading) {
        self.init(value: value, tint: tint) { label }
    }
}
