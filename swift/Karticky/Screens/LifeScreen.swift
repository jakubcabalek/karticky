import KartickyUI
import SwiftUI

/// Hra (docs/redesign/Hra.dc.html): panely hráčů v přechodech barev many se zlatým vnitřním
/// rámečkem a vinětou, horní otočený, životy v Cinzelu. Celé počítadlo přijde ve fázi 6.
struct LifeScreen: View {
    var body: some View {
        VStack(spacing: 6) {
            LifePanel(name: "Hráč 2", color: .blue, life: 40).rotationEffect(.degrees(180))
            LifePanel(name: "Hráč 1", color: .red, life: 40)
        }
        .padding(6)
        .background(Color(hex: 0x0D0A08).ignoresSafeArea())
        .overlay {
            Text("Počítadlo přijde ve fázi 6")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(hex: 0xF3EEE7))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background {
                    Capsule()
                        .fill(Color(hex: 0x120D09, opacity: 0.88))
                        .overlay(Capsule().strokeBorder(Color(hex: 0xD9A653, opacity: 0.55), lineWidth: 1))
                        .shadow(color: .black.opacity(0.5), radius: 15, y: 10)
                }
        }
    }
}

/// Panel hráče: přechod barvy many, zlatý vnitřní rámeček, viněta, jméno a životy v Cinzelu.
struct LifePanel: View {
    let name: String
    let color: ManaColor
    let life: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        LinearGradient(colors: color.lifeGradient, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                // Viněta: okraje tmavnou.
                RadialGradient(colors: [.clear, .black.opacity(0.4)], center: .center, startRadius: 60, endRadius: 320)
            }
            .overlay {
                VStack(spacing: 4) {
                    Text(verbatim: name)
                        .font(.cinzel(14, relativeTo: .subheadline))
                        .tracking(1)
                        .opacity(0.9)
                    Text(verbatim: "\(life)")
                        .font(.cinzel(76, relativeTo: .largeTitle))
                        .monospacedDigit()
                        .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Color(hex: 0xF0CF8A, opacity: 0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.18), lineWidth: 5)
                    .padding(1)
            }
            .accessibilityElement()
            .accessibilityLabel("\(name): \(life) životů")
    }
}

#Preview { LifeScreen() }
