import KartickyCore
import KartickyUI
import SwiftUI

/// Mana k dispozici ve zkušební hře: celkem a kolik zdrojů umí kterou barvu.
struct GoldfishManaRow: View {
    let mana: ManaSummary

    var body: some View {
        HStack(spacing: 8) {
            Text("Mana \(mana.total)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.kartickyHeading)
            ForEach(manaColors, id: \.self) { letter in
                if let count = mana.byColor[letter], let color = ManaColor(rawValue: letter) {
                    HStack(spacing: 3) {
                        Circle().fill(color.color).frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.25)))
                        Text(verbatim: "\(count)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Text(verbatim: "\(color.czechName) \(count)"))
                }
            }
            Spacer(minLength: 0)
        }
    }
}
