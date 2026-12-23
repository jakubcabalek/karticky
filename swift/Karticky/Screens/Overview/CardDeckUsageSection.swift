import KartickyCore
import KartickyUI
import SwiftUI

/// „V balíčcích“ v detailu karty: které balíčky kartu používají, kolik kusů potřebují
/// a kolik jich je ve sbírce. Ťuknutí na balíček ho otevře. Když balíčky dohromady potřebují víc, nabídne doplnit Chci.
struct CardDeckUsageSection: View {
    let card: CardPrinting
    @Environment(AppModel.self) private var model
    @Environment(\.appLinks) private var links
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var wished = 0

    var body: some View {
        let usage = model.deckUsage(of: card)
        if !usage.isEmpty {
            let needed = usage.reduce(0) { $0 + $1.quantity }
            let owned = copiesOf(model.library.collection, card)
            let shortfall = max(0, needed - owned)
            let inWishlist = copiesOf(model.library.wishlist, card)
            VStack(alignment: .leading, spacing: 10) {
                Ornament(verbatim: "V balíčcích · \(usage.count)")
                ForEach(usage) { item in
                    Button { links.openDeck(item.deckId) } label: {
                        HStack(spacing: 10) {
                            // Při velkém písmu patří místo názvu; „Mám doma / Online návrh“ je i slovy.
                            if !typeSize.isAccessibilitySize {
                                Image(systemName: item.kind == .physical ? "house.fill" : "cloud.fill")
                                    .foregroundStyle(Color.kartickyAccent)
                                    .frame(width: 28)
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: item.deckName).font(.body.weight(.semibold))
                                Text(verbatim: item.kind.label).font(.caption).foregroundStyle(Color.kartickyMuted)
                            }
                            Spacer(minLength: 8)
                            Text(verbatim: "\(item.quantity)×").font(.body.monospacedDigit())
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.kartickyMuted)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Otevře balíček")
                }
                summary(needed: needed, owned: owned, shortfall: shortfall)
                if shortfall > 0 {
                    Button {
                        model.wish(card, atLeast: shortfall)
                        wished += 1
                    } label: {
                        Label(
                            inWishlist >= shortfall ? "V Chci už je \(inWishlist)×" : "Přidat \(shortfall - inWishlist) do Chci",
                            systemImage: "star.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.kartickyQuiet)
                    .disabled(inWishlist >= shortfall)
                }
            }
            .sensoryFeedback(.success, trigger: wished)
        }
    }

    private func summary(needed: Int, owned: Int, shortfall: Int) -> some View {
        let text = shortfall > 0
            ? "Balíčky potřebují \(needed)×, ve sbírce máš \(owned)×. Chybí \(shortfall)×."
            : "Balíčky potřebují \(needed)×, ve sbírce máš \(owned)×. Každý balíček má vlastní kusy."
        return Text(verbatim: text)
            .font(.subheadline)
            .foregroundStyle(shortfall > 0 ? Color.kartickyWarning : Color.kartickyPositive)
            .fixedSize(horizontal: false, vertical: true)
    }
}
