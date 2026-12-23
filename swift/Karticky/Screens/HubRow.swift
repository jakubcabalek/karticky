import KartickyUI
import SwiftUI

/// Panel s řádky rozcestníku (Hra) nebo s jedním samostatným řádkem; mezi řádky je vlásková linka.
struct HubPanel<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id {
                        Rectangle()
                            .fill(Color.kartickyHairline)
                            .frame(height: 1)
                            // Linka začíná pod textem, ne pod ikonou.
                            .padding(.leading, typeSize.isAccessibilitySize ? 14 : 64)
                    }
                }
            }
        }
        .buttonStyle(.kartickyPressable)
        .kartickyPanel()
    }
}

/// Řádek rozcestníku (Hra, přehledy): barevná ikona, název, jeden řádek podrobností a šipka. Patří do `HubPanel`.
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
                IconTile(systemImage: systemImage, tint: tint)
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
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct HubRow: View {
    private let label: HubRowLabel
    private let action: () -> Void

    init(
        _ title: LocalizedStringKey, detail: LocalizedStringKey, systemImage: String, tint: Color = .kartickyAccent,
        action: @escaping () -> Void
    ) {
        label = HubRowLabel(title, detail: detail, systemImage: systemImage, tint: tint)
        self.action = action
    }

    var body: some View {
        Button(action: action) { label }
    }
}
