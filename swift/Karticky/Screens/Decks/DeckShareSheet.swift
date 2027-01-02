import KartickyCore
import KartickyUI
import SwiftUI

/// Sdílení balíčku: obrázek se seznamem (velitel, karty podle typů) a seznam jako text.
struct DeckShareSheet: View {
    let deck: Deck
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                ScreenHeader("Sdílet balíček", lore: "Ukaž armádu přátelům", compact: true)
                    .padding(.horizontal)
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                            .accessibilityLabel(Text("Obrázek balíčku \(deck.name)"))
                    } else {
                        ProgressView("Připravuji obrázek…")
                            .frame(maxWidth: .infinity, minHeight: 300)
                    }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                buttons.padding().background {
                    // List na iPadu je nízký a obrázek zajíždí pod tlačítka, tak pod nimi nesmí prosvítat.
                    if UIDevice.current.userInterfaceIdiom == .pad { Rectangle().fill(.bar).ignoresSafeArea() }
                }
            }
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Sdílet balíček")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } }
            }
        }
        // iPad: vyšší list, ať je z obrázku vidět víc. Telefonu se to netýká.
        .presentationSizing(.page)
        .task { image = await render() }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if let image {
                let picture = Image(uiImage: image)
                ShareLink(item: picture, preview: SharePreview(Text(verbatim: deck.name), image: picture)) {
                    Label("Sdílet obrázek", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.gold)
            }
            ShareLink(item: deckToText(deck), subject: Text(verbatim: deck.name)) {
                Label("Sdílet seznam jako text", systemImage: "doc.plaintext")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Button {
                UIPasteboard.general.string = deckToText(deck)
                copied = true
            } label: {
                Label(copied ? "Zkopírováno" : "Zkopírovat seznam", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .sensoryFeedback(.success, trigger: copied)
        }
    }

    /// Obrázky velitelů se stáhnou (nebo vezmou z cache) předem: ImageRenderer kreslí hned a na nic nečeká.
    private func render() async -> UIImage? {
        var art: [UIImage] = []
        for entry in deck.commander.prefix(2) {
            if let url = entry.card.imageNormal ?? entry.card.imageSmall, let picture = await CardImageCache.shared.image(for: url) {
                art.append(picture)
            }
        }
        let renderer = ImageRenderer(content: DeckShareCard(deck: deck, art: art).environment(\.colorScheme, .light))
        renderer.scale = 3
        return renderer.uiImage
    }
}

/// Obrázek balíčku: hlavička s velitelem, seznam ve dvou sloupcích, Scryfall a Wizards v patičce.
/// Pevná šířka a světlý pergamen, ať vypadá stejně v jakémkoli vzhledu telefonu.
struct DeckShareCard: View {
    let deck: Deck
    let art: [UIImage]

    static let width: CGFloat = 400

    var body: some View {
        let sections = deckShareSections(deck)
        let list = deck.commander.isEmpty ? sections : Array(sections.dropFirst())
        let columns = Self.split(list)
        VStack(alignment: .leading, spacing: 14) {
            header
            Rectangle().fill(Color.kartickyGoldLine).frame(height: 1)
            HStack(alignment: .top, spacing: 16) {
                column(columns.0)
                column(columns.1)
            }
            Text("Kartičky · Data o kartách: Scryfall · Obrázky karet © Wizards of the Coast")
                .font(.system(size: 8))
                .foregroundStyle(Color.kartickyMuted)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(20)
        .frame(width: Self.width)
        .background(
            Color(hex: 0xF4F3F0)
        )
        .overlay(alignment: .top) { Rectangle().fill(Color.kartickyAccentFill).frame(height: 4) }
        // Obrázek je vždy světlý: barvy textu bere ze světlého režimu i v tmavé aplikaci
        // (jinak by světlé nadpisy tmavého režimu na světlém podkladu zmizely).
        .environment(\.colorScheme, .light)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            if !art.isEmpty {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(art.enumerated()), id: \.offset) { index, picture in
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFit()
                            .frame(width: art.count > 1 ? 96 : 120)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .offset(x: CGFloat(index) * 24, y: CGFloat(index) * 30)
                    }
                }
                .padding(.trailing, CGFloat(art.count - 1) * 24)
                .padding(.bottom, CGFloat(art.count - 1) * 30)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: deck.name)
                    .font(.cinzelFixed(22))
                    .foregroundStyle(Color.kartickyHeading)
                    .fixedSize(horizontal: false, vertical: true)
                if !deck.commander.isEmpty {
                    Text(verbatim: deck.commander.map(\.card.name).joined(separator: " + "))
                        .font(.lore(15))
                        .foregroundStyle(Color.kartickyLore)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(verbatim: "\(deck.deckFormat.label) · \(cardsWord(cardCount))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.kartickyAccent)
                if !identity.isEmpty { ManaDots(colors: identity, size: 16) }
            }
        }
    }

    private func column(_ sections: [DeckShareSection]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(sections, id: \.title) { section in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(section.title.uppercased()) (\(section.count))")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(Color.kartickyAccent)
                    ForEach(section.lines, id: \.name) { line in
                        Text(verbatim: "\(line.quantity) \(line.name)")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.kartickyHeading)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var cardCount: Int {
        (deck.commander + deck.main).reduce(0) { $0 + $1.quantity }
    }

    /// Barvy velitele, bez velitele všech karet; v pořadí WUBRG.
    private var identity: [ManaColor] {
        let cards = deck.commander.isEmpty ? deck.main : deck.commander
        let letters = Set(cards.flatMap(\.card.colorIdentity))
        return ManaColor.allCases.filter { $0 != .colorless && letters.contains($0.rawValue) }
    }

    /// Dva sloupce s podobným počtem řádků; oddíly zůstanou celé a v pořadí.
    static func split(_ sections: [DeckShareSection]) -> ([DeckShareSection], [DeckShareSection]) {
        let rows = sections.map { $0.lines.count + 2 }
        let total = rows.reduce(0, +)
        var left = 0
        var cut = 0
        while cut < sections.count, left + rows[cut] / 2 < total / 2 {
            left += rows[cut]
            cut += 1
        }
        return (Array(sections[..<cut]), Array(sections[cut...]))
    }
}

#if DEBUG
#Preview {
    ScrollView { DeckShareCard(deck: Library.sample.decks[0], art: []) }
}
#endif
