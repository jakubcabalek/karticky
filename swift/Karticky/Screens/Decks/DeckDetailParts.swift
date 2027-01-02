import KartickyCore
import KartickyUI
import SwiftUI

/// Hodnota celého balíčku (velitel, balíček i sideboard) v EUR.
func deckValue(_ deck: Deck) -> Double {
    deckEntries(deck).reduce(0) { $0 + (entryPrice($1, .eur) ?? 0) * Double($1.quantity) }
}

/// Nejlepší známá cena karty v EUR (obyčejná, jinak foil).
func bestPrice(_ card: CardPrinting) -> Double? {
    card.prices.eur ?? card.prices.eurFoil
}

enum DeckSheet: Identifiable {
    case search, missing, hand, paste, edhrec, suggestions, share
    case card(CardEntry, DeckBoard)

    var id: String {
        switch self {
        case .search: "search"
        case .missing: "missing"
        case .hand: "hand"
        case .paste: "paste"
        case .edhrec: "edhrec"
        case .suggestions: "suggestions"
        case .share: "share"
        case .card(let entry, let board): "card-\(board)-\(entry.key)"
        }
    }
}

/// Hlavička balíčku: přechod barev velitele, jeho karta, formát a barvy, jméno v Cinzelu.
struct DeckHeader: View {
    let deck: Deck
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var zoomed = false

    var body: some View {
        let summary = DeckSummary(deck: deck, collection: model.library.collection)
        let colorNames = summary.colors.isEmpty
            ? ManaColor.colorless.czechName : summary.colors.map(\.czechName).joined(separator: " + ")
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        let gradientColors: [ManaColor] = summary.colors.count == 1
            ? [summary.colors[0], summary.colors[0]]
            : summary.colors.isEmpty ? [.colorless, .colorless] : summary.colors
        layout {
            if let commander = summary.commander {
                // Ťuknutím se velitel zvětší přes celou obrazovku.
                Button { zoomed = true } label: {
                    CardImage(commander)
                        .frame(width: 96)
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 6)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Zvětší velitele přes celou obrazovku.")
                .cardZoom(deck.commander.first?.card, isPresented: $zoomed)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "\(summary.format) · \(colorNames) · \(deck.kind.label)")
                    .font(.caption.weight(.bold))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.kartickyLore)
                Text(verbatim: deck.name)
                    .font(.cinzel(26, relativeTo: .title))
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                if !deck.commander.isEmpty {
                    Text("Velitel: \(deck.commander.map { $0.card.printedName ?? $0.card.name }.joined(separator: " a "))")
                        .font(.lore(17))
                        .foregroundStyle(Color.kartickyLore)
                }
                ManaDots(colors: summary.colors, size: 14)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .background(alignment: .top) {
            LinearGradient(
                colors: gradientColors.map { $0.color.opacity(0.3) },
                startPoint: .leading, endPoint: .trailing
            )
            .mask(LinearGradient(
                // Na iPadu (i v úzkém okně) přechod nezačíná u kraje displeje, mizí proto i nahoru.
                stops: sizeClass == .regular || UIDevice.current.userInterfaceIdiom == .pad
                    ? [.init(color: .clear, location: 0), .init(color: .black, location: 0.35), .init(color: .clear, location: 1)]
                    : [.init(color: .black, location: 0), .init(color: .clear, location: 1)],
                startPoint: .top, endPoint: .bottom
            ))
            .mask {
                // Na iPadu přechod nekončí na kraji displeje, do stran proto mizí.
                let edge = sizeClass == .regular ? 0.0 : 1.0
                LinearGradient(
                    stops: [.init(color: .black.opacity(edge), location: 0), .init(color: .black, location: 0.2),
                            .init(color: .black, location: 0.8), .init(color: .black.opacity(edge), location: 1)],
                    startPoint: .leading, endPoint: .trailing
                )
            }
            .padding(.horizontal, sizeClass == .regular ? -60 : -20)
            .padding(.top, -60)
            .accessibilityHidden(true)
        }
    }
}

/// Řádek karty v balíčku: malá karta, počet, jméno, mana a typ; žlutě kolik chybí ve sbírce.
struct DeckCardRow: View {
    let entry: CardEntry
    let owned: Int
    var isCommander = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let card = CardSummary(entry: entry)
        HStack(spacing: 12) {
            CardImage(card).frame(width: typeSize.isAccessibilitySize ? 56 : 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if !isCommander {
                        Text(verbatim: "\(entry.quantity)×")
                            .monospacedDigit()
                            .foregroundStyle(Color.kartickyAccent)
                    }
                    Text(card.name)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
                .font(.body.weight(.semibold))
                HStack(spacing: 8) {
                    if !card.manaCost.isEmpty { ManaDots(cost: card.manaCost, size: 12) }
                    DeckCardMissing(entry: entry, owned: owned)
                        .font(.caption.weight(.semibold))
                }
            }
            Spacer(minLength: 8)
            PriceText(card.price, currency: card.currency, showsChange: false)
                .font(.subheadline)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Jak ukázat karty balíčku (jako typy zobrazení v Archidektu). Skupiny podle typu zůstávají.
enum DeckCardLayout: String, CaseIterable {
    /// Řádky s malou kartou (výchozí).
    case list
    /// Řádky s ilustrací karty v pozadí.
    case art
    /// Velké obrázky celých karet.
    case images
    /// Hustý textový seznam: počet a jméno.
    case text

    var title: LocalizedStringKey {
        switch self {
        case .list: "Seznam"
        case .art: "Ilustrace"
        case .images: "Velké obrázky"
        case .text: "Jen text"
        }
    }

    var systemImage: String {
        switch self {
        case .list: "list.bullet.rectangle"
        case .art: "photo"
        case .images: "square.grid.2x2"
        case .text: "text.justify.left"
        }
    }
}

/// Výběr zobrazení karet nad seznamem: ikona zobrazení (při velkém písmu i s názvem), ťuknutí nabídne ostatní.
struct DeckCardLayoutMenu: View {
    @Binding var layout: DeckCardLayout
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Menu {
            Picker("Zobrazení karet", selection: $layout) {
                ForEach(DeckCardLayout.allCases, id: \.self) { item in
                    Label(item.title, systemImage: item.systemImage).tag(item)
                }
            }
        } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    Label(layout.title, systemImage: layout.systemImage).frame(maxWidth: .infinity)
                } else {
                    Image(systemName: layout.systemImage)
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 36)
        }
        .buttonStyle(.bordered)
        .tint(Color.kartickyHeading)
        .accessibilityLabel(Text("Zobrazení karet"))
        .accessibilityValue(Text(layout.title))
    }
}

/// Kolik karty chybí ve sbírce (žlutě), nebo nic.
private struct DeckCardMissing: View {
    let entry: CardEntry
    let owned: Int

    var body: some View {
        if owned < entry.quantity {
            Label {
                Text(owned == 0 ? "nemáš" : "máš \(owned) z \(entry.quantity)")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .foregroundStyle(Color.kartickyWarning)
        }
    }
}

/// Karta v balíčku jako velký obrázek: počet v rohu, pod obrázkem cena nebo kolik chybí.
struct DeckCardTile: View {
    let entry: CardEntry
    let owned: Int
    var isCommander = false

    var body: some View {
        let card = CardSummary(entry: entry)
        VStack(alignment: .leading, spacing: 4) {
            CardImage(card)
                .foilShine(card.foil)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                .overlay(alignment: .topLeading) {
                    if !isCommander, entry.quantity > 1 {
                        Text(verbatim: "\(entry.quantity)×")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(.black.opacity(0.75)))
                            .padding(6)
                    }
                }
            HStack(spacing: 6) {
                DeckCardMissing(entry: entry, owned: owned)
                Spacer(minLength: 4)
                PriceText(card.price, currency: card.currency, showsChange: false)
            }
            .font(.caption.weight(.semibold))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Řádek s ilustrací karty v pozadí (zleva ztmavená, ať jde číst jméno, mana a cena).
struct DeckCardArtRow: View {
    let entry: CardEntry
    let owned: Int
    var isCommander = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var art: UIImage?

    /// Scryfall má výřez ilustrace (`art_crop`) na stejné adrese jako obrázek karty.
    private var artURL: URL? {
        guard let url = entry.card.imageNormal ?? entry.card.imageSmall else { return nil }
        return URL(string: url.absoluteString
            .replacingOccurrences(of: "/normal/", with: "/art_crop/")
            .replacingOccurrences(of: "/small/", with: "/art_crop/"))
    }

    var body: some View {
        let card = CardSummary(entry: entry)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !isCommander {
                    Text(verbatim: "\(entry.quantity)×").monospacedDigit()
                } else {
                    Image(systemName: "crown.fill").font(.caption)
                }
                Text(card.name).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
            .font(.headline)
            .foregroundStyle(.white)
            HStack(spacing: 8) {
                if !card.manaCost.isEmpty { ManaDots(cost: card.manaCost, size: 14) }
                Spacer(minLength: 4)
                PriceText(card.price, currency: card.currency, showsChange: false)
                    .foregroundStyle(.white)
            }
            .font(.subheadline.weight(.semibold))
            DeckCardMissing(entry: entry, owned: owned)
                .font(.caption.weight(.semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        // Pozadí je vždy tmavá ilustrace: cena a „nemáš“ v barvách tmavého režimu, ať jsou čitelné i ve světlém.
        .environment(\.colorScheme, .dark)
        .background {
            ZStack {
                LinearGradient(colors: placeholderColors(card.colors), startPoint: .topLeading, endPoint: .bottomTrailing)
                if let art {
                    Image(uiImage: art).resizable().scaledToFill()
                }
                LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
            }
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isCommander ? Color.kartickyAccent : Color.kartickyHairline, lineWidth: 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: artURL) {
            guard let artURL else { return }
            if let cached = CardImageCache.shared.cachedImage(for: artURL) {
                art = cached
                return
            }
            art = await CardImageCache.shared.image(for: artURL)
        }
    }
}

/// Než se ilustrace načte (nebo bez sítě): barvy karty do tmava.
private func placeholderColors(_ colors: [ManaColor]) -> [Color] {
    let dark = Color(hex: 0x15171D)
    return colors.isEmpty ? [Color(hex: 0x2A2E38), dark] : colors.map { $0.color.opacity(0.7) } + [dark]
}

/// Hustý textový řádek: počet, jméno a mana; žlutě když karta ve sbírce chybí.
struct DeckCardTextRow: View {
    let entry: CardEntry
    let owned: Int
    var isCommander = false

    var body: some View {
        let card = CardSummary(entry: entry)
        HStack(spacing: 10) {
            Text(verbatim: isCommander ? "" : "\(entry.quantity)")
                .monospacedDigit()
                .foregroundStyle(Color.kartickyAccent)
                .frame(minWidth: 18, alignment: .trailing)
            Text(card.name)
                .lineLimit(1)
                .foregroundStyle(owned < entry.quantity ? Color.kartickyWarning : Color.primary)
            Spacer(minLength: 6)
            if !card.manaCost.isEmpty { ManaDots(cost: card.manaCost, size: 11) }
        }
        .font(.subheadline)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(owned < entry.quantity ? Text(owned == 0 ? "nemáš" : "máš \(owned) z \(entry.quantity)") : Text(verbatim: ""))
    }
}

/// Ťuknutí otevře kartu, podržení nabídne úpravy (stejné ve všech zobrazeních).
struct DeckCardActions<Menu: View>: ViewModifier {
    let open: () -> Void
    @ViewBuilder let menu: () -> Menu

    func body(content: Content) -> some View {
        content
            .onTapGesture(perform: open)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Ukáže kartu a její text")
            .contextMenu { menu() }
    }
}
