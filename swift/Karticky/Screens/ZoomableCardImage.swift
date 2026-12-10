import KartickyCore
import KartickyUI
import SwiftUI

/// Malá karta v řádku seznamu, kterou jde ťuknutím zvětšit přes celou obrazovku (`CardZoomView`:
/// velký obrázek, přiblížení prsty, text a klíčová slova). Zbytek řádku dělá dál své
/// (otevře nabídky, přidá kartu…). Pro řádky, odkud nevede cesta k velkému obrázku karty.
struct ZoomableCardImage: View {
    let card: CardPrinting
    var finish: Finish = .nonfoil
    let width: CGFloat
    @State private var zoomed = false

    var body: some View {
        Button { zoomed = true } label: {
            CardImage(
                url: card.imageNormal ?? card.imageSmall, name: card.printedName ?? card.name,
                colors: ManaColor.from(card.colors)
            )
                .foilShine(finish == .foil)
                .frame(width: width)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: card.printedName ?? card.name))
        .accessibilityHint("Zvětší kartu přes celou obrazovku.")
        .cardZoom(card, isPresented: $zoomed)
    }
}

extension View {
    /// Zvětšení karty z mřížky, kde ťuknutí dělá něco jiného (draft, zkušební hra, ruka):
    /// otevře stejný celoobrazovkový náhled jako detail karty.
    func cardZoom<Item: Identifiable>(item: Binding<Item?>, card: @escaping (Item) -> CardPrinting) -> some View {
        fullScreenCover(item: item) { CardZoomView(card: card($0)) }
    }
}
