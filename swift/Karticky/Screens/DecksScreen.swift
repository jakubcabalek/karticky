import KartickyUI
import SwiftUI

/// Balíček v seznamu. Fáze 4 ho naplní z knihovny.
struct DeckSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let format: String
    let commander: CardSummary?
    let colors: [ManaColor]
    let cardCount: Int
    let targetCount: Int
    let missing: Int
}

/// Balíčky: zlacené panely s hlavičkou v barvách velitele. Skutečná data napojí B5,
/// detail balíčku (docs/redesign/Balicek.dc.html) přijde s ním.
struct DecksScreen: View {
    var decks: [DeckSummary] = Sample.decks

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader("Balíčky", lore: "Tvoje armády do bitvy") {
                        Button {} label: {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .bold))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(GoldButtonStyle(cornerRadius: 22, horizontalPadding: 0))
                        .accessibilityLabel("Nový balíček")
                    }
                    if decks.isEmpty {
                        ContentUnavailableView(
                            "Žádné balíčky", systemImage: "rectangle.stack",
                            description: Text("Založ balíček nebo vlož seznam karet.")
                        )
                        .foregroundStyle(Color.kartickyLore)
                        .padding(.top, 24)
                    }
                    ForEach(decks) { deck in
                        DeckRow(deck: deck)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .kartickyScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

/// Balíček v seznamu: karta velitele, jméno v Cinzelu, barvy a formát, počet karet a co chybí.
struct DeckRow: View {
    let deck: DeckSummary
    @Environment(\.dynamicTypeSize) private var typeSize

    private var colorNames: String {
        deck.colors.isEmpty ? ManaColor.colorless.czechName : deck.colors.map(\.czechName).joined(separator: " + ")
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        layout {
            if let commander = deck.commander {
                CardImage(commander)
                    .frame(width: typeSize.isAccessibilitySize ? 92 : 64)
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 5)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: "\(deck.format) · \(colorNames)")
                    .font(.caption.weight(.bold))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.kartickyLore)
                Text(verbatim: deck.name)
                    .font(.cinzel(20, relativeTo: .title3))
                    .foregroundStyle(Color.kartickyHeading)
                HStack(spacing: 10) {
                    ManaDots(colors: deck.colors, size: 14)
                    Text(verbatim: "\(deck.cardCount)/\(deck.targetCount) karet")
                        .foregroundStyle(Color.kartickyMuted)
                    if deck.missing > 0 {
                        Label {
                            Text(verbatim: "chybí \(deck.missing)")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(Color.kartickyWarning)
                    }
                }
                .font(.footnote.weight(.medium))
                .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(alignment: .top) {
            // Hlavička v přechodu barev velitele, mizí do panelu.
            LinearGradient(
                colors: (deck.colors.count == 1 ? [deck.colors[0], deck.colors[0]] : deck.colors).map { $0.color.opacity(0.35) },
                startPoint: .leading, endPoint: .trailing
            )
            .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityHidden(true)
        }
        .gildedPanel()
        .accessibilityElement(children: .combine)
    }
}

#Preview { DecksScreen() }
