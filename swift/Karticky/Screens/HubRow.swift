import KartickyUI
import SwiftUI

/// Řádek rozcestníku (Hra, přehledy): ikona, název, jeden řádek podrobností a šipka.
/// `HubRowLabel` je jen vzhled (do `NavigationLink`), `HubRow` je tlačítko s akcí.
struct HubRowLabel: View {
    private let title: LocalizedStringKey
    private let detail: Text
    private let systemImage: String
    private let tint: Color
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: LocalizedStringKey, detail: Text, systemImage: String, tint: Color = .kartickyAccent) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.tint = tint
    }

    init(_ title: LocalizedStringKey, detail: LocalizedStringKey, systemImage: String, tint: Color = .kartickyAccent) {
        self.init(title, detail: Text(detail), systemImage: systemImage, tint: tint)
    }

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                    .frame(width: 26)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                detail.font(.caption).foregroundStyle(Color.kartickyLore)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.kartickyMuted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.kartickyChip))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.kartickyGoldLine))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct HubRow: View {
    private let label: HubRowLabel
    private let action: () -> Void

    init(_ title: LocalizedStringKey, detail: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        label = HubRowLabel(title, detail: detail, systemImage: systemImage)
        self.action = action
    }

    var body: some View {
        Button(action: action) { label }.buttonStyle(.plain)
    }
}
