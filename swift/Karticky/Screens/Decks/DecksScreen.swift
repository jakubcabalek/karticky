import KartickyCore
import KartickyUI
import SwiftUI

/// Balíček v seznamu: jméno, formát, velitel, barvy, počet karet a kolik chybí ve sbírce.
struct DeckSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let format: String
    var kind: DeckKind = .online
    let commander: CardSummary?
    let colors: [ManaColor]
    let cardCount: Int
    let targetCount: Int
    let missing: Int
}

extension DeckSummary {
    init(deck: Deck, collection: [CardEntry]) {
        let format = deck.deckFormat
        let played = deck.commander + deck.main
        // Barvy: identita velitele, bez velitele barvy karet balíčku.
        let letters = deck.commander.isEmpty
            ? played.flatMap { $0.card.colors.isEmpty ? $0.card.colorIdentity : $0.card.colors }
            : deck.commander.flatMap(\.card.colorIdentity)
        self.init(
            id: deck.id, name: deck.name, format: format.label, kind: deck.kind,
            commander: deck.commander.first.map { CardSummary(entry: $0) },
            colors: ManaColor.from(Array(Set(letters))).filter { $0 != .colorless },
            cardCount: played.reduce(0) { $0 + $1.quantity },
            targetCount: format.targetCount,
            // Fyzický balíček máš doma celý; „chybí“ dává smysl jen u online návrhu.
            missing: deck.kind == .online ? missingForDeck(deck, collection).reduce(0) { $0 + $1.missing } : 0
        )
    }
}

extension DeckFormat {
    /// Kolik karet má mít balíček (Commander přesně 100 s velitelem, jinak aspoň 60).
    var targetCount: Int { self == .commander ? 100 : 60 }
}

/// Balíčky: zlacené panely s hlavičkou v barvách velitele (docs/redesign/Balicek.dc.html).
/// Ťuknutí otevře balíček, podržení nabídne smazání, „+“ založí nový (i vložením seznamu).
/// Nahoře jen jedno hlavní tlačítko („+“) a erb; Statistiky her a Draft jsou v záložce Hra.
struct DecksScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appLinks) private var links
    @Environment(\.tabReselected) private var tabReselected
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var path: [DeckRoute]
    @State private var creating = false
    @State private var deleting: Deck?
    /// Balíček, který se má otevřít zvenku (draft ze záložky Hra); po otevření se vynuluje.
    @Binding private var openDeck: String?

    init(path: [String] = [], openDeck: Binding<String?> = .constant(nil)) {
        _path = State(initialValue: path.map { .deck($0) })
        _openDeck = openDeck
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader("Balíčky") {
                        if !model.library.decks.isEmpty {
                            Button { creating = true } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 18, weight: .bold))
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(GoldButtonStyle(cornerRadius: 22, horizontalPadding: 0))
                            .accessibilityLabel("Nový balíček")
                        }
                        ProfileButton()
                    }
                    DeckOverviewLinks()
                    if !model.isLoaded {
                        LibraryStatusView(failed: model.loadFailed) { await model.load() }
                    } else if model.library.decks.isEmpty {
                        ContentUnavailableView {
                            Label("Žádné balíčky", systemImage: "rectangle.stack")
                        } description: {
                            Text("Založ balíček, vlož seznam karet z Moxfieldu nebo Archidektu, nebo ho naskenuj.")
                        } actions: {
                            Button("Nový balíček") { creating = true }
                                .buttonStyle(.gold)
                            Button("Naskenovat balíček", systemImage: "viewfinder") { links.scan() }
                                .frame(minHeight: 44)
                        }
                        .foregroundStyle(Color.kartickyLore)
                        .padding(.top, 24)
                    }
                    ForEach(DeckKind.allCases, id: \.self) { kind in
                        let decks = model.library.decks.filter { $0.kind == kind }
                        if !decks.isEmpty {
                            Ornament(verbatim: "\(kind == .physical ? "Mám doma" : "Online návrhy") · \(decks.count)")
                                .padding(.top, 4)
                            if sizeClass == .regular {
                                // iPad: balíčky vedle sebe.
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14, alignment: .top)], spacing: 14) {
                                    rows(decks)
                                }
                            } else {
                                rows(decks)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollPosition($scroll)
            .onChange(of: tabReselected) {
                if path.isEmpty { withAnimation { scroll.scrollTo(edge: .top) } }
                path = []
            }
            .kartickyScreenBackground(width: .wide)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DeckRoute.self) { route in
                switch route {
                case .deck(let id):
                    // Vlastní identita: skok z balíčku do balíčku jinak nechá odrolování a záložku předchozího.
                    DeckDetailScreen(deckId: id) { path.append(.deck($0)) }.id(id)
                case .shopping: ShoppingListScreen()
                case .conflicts: DeckConflictsScreen()
                case .build: BuildFromCollectionScreen()
                }
            }
            // `task(id:)` běží i při prvním zobrazení záložky (onChange by první hodnotu minul).
            .task(id: openDeck) {
                guard let id = openDeck else { return }
                path = [.deck(id)]
                openDeck = nil
            }
            .sheet(isPresented: $creating) {
                DeckImportSheet(mode: .new) { id in path.append(.deck(id)) }
            }
            .confirmationDialog(
                Text(verbatim: "Smazat „\(deleting?.name ?? "")“?"),
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible, presenting: deleting
            ) { deck in
                Button("Smazat balíček", role: .destructive) { model.deleteDeck(deck.id) }
            } message: { _ in
                Text("Karty ve sbírce zůstanou.")
            }
        }
    }

    private func rows(_ decks: [Deck]) -> some View {
        ForEach(decks) { deck in
            NavigationLink(value: DeckRoute.deck(deck.id)) {
                DeckRow(deck: DeckSummary(deck: deck, collection: model.library.collection))
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button(
                    deck.kind == .physical ? "Přesunout do online návrhů" : "Mám ho doma",
                    systemImage: deck.kind == .physical ? "cloud" : "house"
                ) {
                    model.setDeckKind(deck.id, to: deck.kind == .physical ? .online : .physical)
                }
                Button("Smazat balíček", systemImage: "trash", role: .destructive) { deleting = deck }
            }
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
                // Počty na jednom řádku; když se nevejdou (velitel vedle, větší písmo), „chybí“ jde pod ně.
                // Při největším písmu vždy pod sebou a s možností zalomit, ať řádek nepřeteče z obrazovky.
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 6) {
                            ManaDots(colors: deck.colors, size: 14)
                            countText
                            missingLabel
                        }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { counts; missingLabel.fixedSize() }
                            VStack(alignment: .leading, spacing: 4) { counts; missingLabel }
                        }
                    }
                }
                .font(.footnote.weight(.medium))
                .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.kartickyAccent)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    private var counts: some View {
        HStack(spacing: 10) {
            ManaDots(colors: deck.colors, size: 14)
            countText.fixedSize()
        }
    }

    private var countText: some View {
        Text(verbatim: "\(deck.cardCount)/\(deck.targetCount) karet")
            .foregroundStyle(Color.kartickyMuted)
    }

    @ViewBuilder
    private var missingLabel: some View {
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
}

#if DEBUG
#Preview { DecksScreen().environment(AppModel.preview()).environment(StatsModel.preview()) }
#Preview("Prázdné") { DecksScreen().environment(AppModel.preview(Library())).environment(StatsModel.preview()) }
#endif
