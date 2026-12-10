import SwiftUI

/// Jak ukázat seznam karet: řádky s malým obrázkem, nebo mřížka velkých obrázků
/// (podle obrázku se tisk nebo karta pozná líp než podle jména edice).
enum CardLayout: String, CaseIterable {
    case list, grid

    var title: LocalizedStringKey {
        switch self {
        case .list: "Seznam"
        case .grid: "Obrázky"
        }
    }

    var systemImage: String {
        switch self {
        case .list: "list.bullet"
        case .grid: "square.grid.2x2"
        }
    }

    var other: CardLayout { self == .list ? .grid : .list }
}

/// Tlačítko do lišty: přepne na druhé zobrazení (ikona ukazuje, kam se přepne).
struct CardLayoutToolbarButton: View {
    @Binding var layout: CardLayout

    var body: some View {
        Button {
            withAnimation(.snappy) { layout = layout.other }
        } label: {
            Label(layout.other.title, systemImage: layout.other.systemImage)
        }
        .accessibilityLabel(Text(layout == .grid ? "Zobrazit jako seznam" : "Zobrazit velké obrázky"))
    }
}

