import KartickyCore
import KartickyUI
import SwiftUI

/// Detail karty (docs/redesign/Karta.dc.html): velká karta, jméno, typ a jazyk, „Text karty“
/// s přepínačem Anglicky / jazyk karty (italská nebo německá karta ukáže nejdřív anglický text)
/// „Jak karta funguje“ (druh každé schopnosti a kdy funguje, AbilityGuide) a „Co karta umí“:
/// česká vysvětlení klíčových slov z offline slovníku (keywords.ts → Keywords.swift).
/// Žádná placená služba; text bere ze Scryfallu. Pod tím upřesnění pravidel (rulings).
/// Přepínač pod kartou: „Jak funguje“ (text, vysvětlení, rulings) a „Verze a ceny“ (všechny verze,
/// z jakých boosterů padá, levnější alternativy; `CardInsightsSections`), ať není všechno pod sebou.
/// Karta mimo Sbírku (z Hledat, balíčku, doporučení) má pod jménem tlačítka Do sbírky a Chci.
/// „Do balíčku“ je vždy: vybere balíček a karta v něm hned je.
struct CardDetailScreen: View {
    let card: CardPrinting
    /// Otevřeno ze Sbírky: klíč uloženého řádku (tisk a provedení jdou změnit, klíč se pak změní).
    var ownedKey: Binding<String>?
    @Environment(AppModel.self) private var model
    @State private var faces: CardFaces?
    @State private var showsPrinted = false
    @State private var rulings: [CardRuling] = []
    @State private var zoomed = false
    @State private var keyword: KeywordExplanation?
    @State private var addedCount = 0
    @State private var tab = Tab.rules
    @Environment(\.appLinks) private var links

    /// Co je pod kartou: jak funguje, nebo kde a za kolik ji sehnat.
    private enum Tab { case rules, versions }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { zoomed = true } label: {
                    CardImage(url: card.imageNormal ?? card.imageSmall, name: card.name, colors: ManaColor.from(card.colors))
                        .frame(maxWidth: 260)
                        .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityHint("Zvětší kartu přes celou obrazovku.")
                header
                if let ownedKey {
                    CollectionEntrySection(key: ownedKey)
                } else {
                    actions
                }
                AddToDeckButton(card: card, finish: ownedKey.map { $0.wrappedValue.hasSuffix(":foil") } == true ? .foil : .nonfoil)
                CardDeckUsageSection(card: card)
                KartickySegmented(selection: $tab, options: [(.rules, "Jak funguje"), (.versions, "Verze a ceny")])
                    .accessibilityLabel("Část detailu")
                switch tab {
                case .rules:
                    rulesPanel
                    howItWorks
                    explanations
                    rulingsSection
                case .versions:
                    CardInsightsSections(card: card)
                }
                Text("Data o kartách: Scryfall")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        // Jméno je velké pod kartou; v liště jen tlačítka (jeden titulek na obrazovku).
        .kartickyNavigationTitle(verbatim: card.printedName ?? card.name)
        .sensoryFeedback(.success, trigger: addedCount)
        .cardZoom(card, isPresented: $zoomed)
        .sheet(item: $keyword) { KeywordSheet(explanation: $0) }
        .task(id: card.id) {
            async let loadedRulings = CardFacesService.shared.rulings(cardId: card.id)
            faces = await CardFacesService.shared.faces(cardId: card.id)
            rulings = await loadedRulings
        }
    }

    private var isForeign: Bool { card.lang != "en" }

    // MARK: - Titulek

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: card.printedName ?? card.name)
                .font(.cinzel(26, relativeTo: .title))
                .foregroundStyle(Color.kartickyHeading)
                .accessibilityAddTraits(.isHeader)
            if isForeign, let printed = card.printedName, printed != card.name {
                Text(verbatim: "anglicky „\(card.name)“")
                    .font(.lore(18))
                    .foregroundStyle(Color.kartickyLore)
            }
            Text(verbatim: subtitle)
                .font(.subheadline)
                .foregroundStyle(Color.kartickyMuted)
            if owned > 0 {
                PositiveBadge(Text(verbatim: "Máš \(owned)×"))
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Do sbírky / Chci

    private var actions: some View {
        let wished = model.library.wishlist.contains { $0.card.id == card.id }
        return HStack(spacing: 10) {
            Button {
                model.add(card, to: .collection)
                addedCount += 1
                links.added(card, to: .collection)
            } label: {
                Label("Do sbírky", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.gold)
            Button {
                if !wished {
                    model.add(card, to: .wishlist)
                    addedCount += 1
                    links.added(card, to: .wishlist)
                }
            } label: {
                Label(wished ? "V Chci" : "Chci", systemImage: wished ? "star.fill" : "star")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.kartickyQuiet)
            .disabled(wished)
            .accessibilityHint(wished ? Text("Karta už je v seznamu Chci.") : Text("Přidá kartu do seznamu Chci, hlídá její cenu."))
        }
    }

    private var subtitle: String {
        let language = isForeign ? CardLanguage.adverb(card.lang).lowercased() : ""
        return [card.typeLine, card.setName, card.collectorNumber, language]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var owned: Int {
        model.library.collection.filter { $0.card.id == card.id }.reduce(0) { $0 + $1.quantity }
    }

    // MARK: - Text karty

    private var rulesPanel: some View {
        GildedPanel {
            VStack(alignment: .leading, spacing: 12) {
                Ornament("Text karty")
                if isForeign {
                    KartickySegmented(selection: $showsPrinted, options: [
                        (false, "Anglicky"), (true, LocalizedStringKey(CardLanguage.adverb(card.lang)))
                    ])
                    .accessibilityLabel("Jazyk textu")
                }
                let shown = faces ?? CardFaces.offline(card)
                faceList(showsPrinted ? shown.printed : shown.english)
            }
        }
    }

    /// U jednostranné karty jen typ a text, u víc stran i jméno každé strany.
    private func faceList(_ faces: [CardFaceText]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(faces.enumerated()), id: \.offset) { _, face in
                VStack(alignment: .leading, spacing: 4) {
                    if faces.count > 1 {
                        Text(verbatim: face.name).font(.headline)
                    }
                    Text(verbatim: face.typeLine)
                        .font(.subheadline.italic())
                        .foregroundStyle(Color.kartickyLore)
                    if face.text.isEmpty {
                        Text("Bez textu pravidel.").foregroundStyle(Color.kartickyMuted)
                    } else {
                        KeywordText(text: face.text, keywords: card.keywords) { keyword = $0 }
                            .font(.body)
                    }
                }
            }
        }
        .textSelection(.enabled)
    }

    // MARK: - Co karta umí

    @ViewBuilder private var explanations: some View {
        let items = card.explanations
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Ornament("Co karta umí")
                ForEach(items, id: \.term) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.term)
                            .font(.headline)
                            .foregroundStyle(Color.kartickyHeading)
                        Text(verbatim: item.text)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

extension CardDetailScreen {
    // MARK: - Jak karta funguje

    /// Druh každé schopnosti a kdy funguje (AbilityGuide v KartickyCore), bez AI a bez sítě.
    @ViewBuilder var howItWorks: some View {
        let guide = card.abilityGuide
        if !guide.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Ornament("Jak karta funguje")
                if let note = guide.typeNote {
                    Text(verbatim: note)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(guide.lines.enumerated()), id: \.offset) { _, line in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: line.title)
                            .font(.headline)
                            .foregroundStyle(Color.kartickyHeading)
                        Text(verbatim: line.text)
                            .font(.footnote.italic())
                            .foregroundStyle(Color.kartickyLore)
                            .lineLimit(3)
                        Text(verbatim: line.summary)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: - Upřesnění pravidel

    @ViewBuilder var rulingsSection: some View {
        if !rulings.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(rulings.enumerated()), id: \.offset) { _, ruling in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: ruling.czechDate)
                                .font(.caption)
                                .foregroundStyle(Color.kartickyMuted)
                            Text(verbatim: ruling.text)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 8)
                .textSelection(.enabled)
            } label: {
                Text("Upřesnění pravidel (\(rulings.count), anglicky)")
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
            }
            .tint(Color.kartickyHeading)
        }
    }
}

#if DEBUG
#Preview("Detail karty") {
    let model = AppModel.preview()
    let fallback = CardPrinting(json: ["id": .string("x"), "name": .string("Lightning Bolt")])
    NavigationStack {
        CardDetailScreen(card: model.library.collection.first?.card ?? fallback)
    }
    .environment(model)
}
#endif
