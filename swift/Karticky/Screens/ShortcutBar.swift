import KartickyUI
import SwiftUI

/// Vedlejší cesty záložky (Sbírka: Chci, Šanony…; Balíčky: Co koupit…) vedle sebe ve stejně širokých
/// buňkách, takže jsou vidět všechny bez posouvání. Při velkém písmu po dvou pod sebou.
struct ShortcutBar<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) { content }
        } else {
            HStack(spacing: 8) { content }.fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Buňka zkratky: ikona, pod ní název, případně počet a zelený odznak v rohu.
struct ShortcutLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    var count: Int?
    var tint: Color = .kartickyAccent
    /// Krátký zelený odznak v rohu („↓ 2“).
    var badge: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(tint)
                .frame(height: 22)
                .accessibilityHidden(true)
            HStack(spacing: 4) {
                Text(title).multilineTextAlignment(.center)
                if let count {
                    Text(verbatim: "\(count)").monospacedDigit().foregroundStyle(tint)
                }
            }
            .font(.caption.weight(.semibold))
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.75)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 4)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 58, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.kartickyChip))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.kartickyGoldLine))
        .overlay(alignment: .topTrailing) {
            if let badge { PositiveBadge(Text(verbatim: badge)).offset(x: 4, y: -7) }
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
