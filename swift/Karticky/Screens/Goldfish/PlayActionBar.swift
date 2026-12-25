import KartickyUI
import SwiftUI

/// Tlačítko spodní lišty zkušební ruky a zkušební hry: ikona nad krátkým popisem, všechna stejně široká.
struct PlayActionButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    init(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.title3)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(Color.kartickyAccent)
    }
}

extension View {
    /// Okraje a pozadí spodní lišty s `PlayActionButton`.
    func playActionBar() -> some View {
        padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.bar)
    }
}
