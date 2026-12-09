import KartickyUI
import SwiftUI

/// Skenování přes celou obrazovku (docs/redesign/Skenovat.dc.html): tmavá záře, zlaté rohy
/// rámečku a zlacený panel dole. Kamera a rozpoznání přijdou ve fázi 5.
struct ScanScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 72)
            ScanFrame()
                .frame(maxWidth: 200, maxHeight: 280)
                .overlay {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(Color(hex: 0xD9A653, opacity: 0.7))
                        .accessibilityHidden(true)
                }
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 8) {
                Text("Skenování se připravuje")
                    .font(.cinzel(18, relativeTo: .title3))
                    .foregroundStyle(Color(hex: 0xF3E6C8))
                    .accessibilityAddTraits(.isHeader)
                Text("Kamera s rozpoznáním karet přijde v další verzi. Pak tu stačí přikládat karty jednu po druhé.")
                    .font(.subheadline)
                    .foregroundStyle(Color(hex: 0xB9AE9F))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Zavřít") { dismiss() }
                    .buttonStyle(.gold)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color(hex: 0x16100B, opacity: 0.9))
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(Color(hex: 0xD9A653, opacity: 0.4), lineWidth: 1)
                    )
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(
                colors: [Color(hex: 0x3A3129), Color(hex: 0x0B0908)], center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 0, endRadius: 420
            )
            .ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            Button("Zavřít", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color(hex: 0xF3EEE7))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(hex: 0x1E1A16, opacity: 0.7)))
                .padding(.horizontal, 16)
                .padding(.top, 8)
        }
        .preferredColorScheme(.dark)
    }
}

#Preview { ScanScreen() }
