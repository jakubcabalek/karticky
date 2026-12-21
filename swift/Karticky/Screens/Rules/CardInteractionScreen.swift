import KartickyCore
import KartickyUI
import SwiftUI

/// „Jak se potkají dvě karty“: vybereš svoji a soupeřovu kartu a obrazovka česky řekne, co se stane
/// (odstranění × ochrana, protikouzlo, souboj, zásobník, náhradní efekty …). Rozbor je bez AI a bez sítě
/// (`explainInteraction` v KartickyCore); ze sítě se jen dotahují oficiální upřesnění (rulings) obou karet.
struct CardInteractionScreen: View {
    @State private var mine: CardPrinting?
    @State private var theirs: CardPrinting?
    @State private var picking: InteractionSide?
    @State private var rulings: [(card: String, ruling: CardRuling)] = []
    private let loadsRulings: Bool

    init(mine: CardPrinting? = nil, theirs: CardPrinting? = nil, loadsRulings: Bool = true) {
        _mine = State(initialValue: mine)
        _theirs = State(initialValue: theirs)
        self.loadsRulings = loadsRulings
    }

    var body: some View {
        List {
            ScreenHeader("Dvě karty", lore: "Jak se spolu vyhodnotí", compact: true)
                .kartickyHeaderRow()
            Section {
                slot(.mine, card: mine)
                slot(.theirs, card: theirs)
                if mine != nil || theirs != nil {
                    Button("Prohodit karty", systemImage: "arrow.up.arrow.down") { (mine, theirs) = (theirs, mine) }
                        .kartickyRow()
                }
            } header: {
                Ornament("Karty")
            }
            if let mine, let theirs {
                InteractionResult(interaction: explainInteraction(mine: mine, theirs: theirs), rulings: rulings)
            } else {
                ContentUnavailableView(
                    "Vyber dvě karty", systemImage: "arrow.left.arrow.right",
                    description: Text("Třeba tvoje odstranění a soupeřův nezničitelný tvor, nebo tvé protikouzlo a jeho kouzlo.")
                )
                .foregroundStyle(Color.kartickyLore)
                .listRowBackground(Color.clear)
            }
            Text("Data o kartách: Scryfall. Rozbor podle textu karet, bez záruky u neobvyklých karet; přesné znění je v pravidlech.")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .listRowBackground(Color.clear)
        }
        .kartickyList()
        .kartickyNavigationTitle("Dvě karty")
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $picking) { side in
            InteractionCardPicker(side: side) { card in
                switch side {
                case .mine: mine = card
                case .theirs: theirs = card
                }
            }
        }
        .task(id: "\(mine?.id ?? "")|\(theirs?.id ?? "")") { await loadRulings() }
    }

    private func slot(_ side: InteractionSide, card: CardPrinting?) -> some View {
        Button {
            picking = side
        } label: {
            HStack(spacing: 12) {
                if let card {
                    CardImage(CardSummary(entry: CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil)))
                        .frame(width: 44)
                } else {
                    Image(systemName: "plus.rectangle.portrait")
                        .font(.title2)
                        .frame(width: 44, height: 62)
                        .foregroundStyle(Color.kartickyAccent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(side.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.kartickyMuted)
                    if let card {
                        Text(verbatim: card.name).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                        Text(verbatim: card.typeLine).font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
                    } else {
                        Text("Vybrat kartu").font(.body.weight(.semibold)).foregroundStyle(Color.kartickyAccent)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kartickyRow()
    }

    /// Upřesnění obou karet, která se týkají toho, co rozbor našel.
    private func loadRulings() async {
        guard loadsRulings, let mine, let theirs else {
            rulings = []
            return
        }
        let interaction = explainInteraction(mine: mine, theirs: theirs)
        async let mineRulings = CardFacesService.shared.rulings(cardId: mine.id)
        async let theirRulings = CardFacesService.shared.rulings(cardId: theirs.id)
        let first = relevantRulings(await mineRulings, interaction: interaction, otherName: theirs.name).map { (mine.name, $0) }
        let second = relevantRulings(await theirRulings, interaction: interaction, otherName: mine.name).map { (theirs.name, $0) }
        guard !Task.isCancelled else { return }
        rulings = first + second
    }
}

enum InteractionSide: String, Identifiable {
    case mine, theirs
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .mine: "Tvoje karta"
        case .theirs: "Soupeřova karta"
        }
    }
}

// MARK: - Výsledek

private struct InteractionResult: View {
    let interaction: CardInteraction
    let rulings: [(card: String, ruling: CardRuling)]

    var body: some View {
        if !interaction.isDirect {
            Section {
                Text("Karty na sebe přímo nepůsobí: žádná neodstraňuje, neruší ani neblokuje tu druhou. "
                    + "Níž je, kdy která jde zahrát a jak se vyhodnotí na zásobníku.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .kartickyRow()
        }
        ForEach(InteractionNote.Kind.allSections, id: \.self) { kind in
            let notes = interaction.notes.filter { $0.kind == kind }
            if !notes.isEmpty {
                Section {
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                        NoteRow(note: note)
                    }
                } header: {
                    Ornament(kind.heading)
                }
                .kartickyRow()
            }
        }
        if !rulings.isEmpty {
            Section {
                DisclosureGroup {
                    ForEach(Array(rulings.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(item.card) · \(item.ruling.czechDate)")
                                .font(.caption)
                                .foregroundStyle(Color.kartickyMuted)
                            Text(verbatim: item.ruling.text)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .textSelection(.enabled)
                    }
                } label: {
                    Text("Oficiální upřesnění (\(rulings.count), anglicky)")
                        .font(.headline)
                        .foregroundStyle(Color.kartickyHeading)
                }
                .tint(Color.kartickyHeading)
            }
            .kartickyRow()
        }
    }
}

private struct NoteRow: View {
    let note: InteractionNote

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: note.title)
                .font(.headline)
                .foregroundStyle(Color.kartickyHeading)
            Text(verbatim: note.text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            if let rule = note.rule {
                if let entry = RulesReference.bundled?.entry(forRule: rule) {
                    NavigationLink {
                        RulesDetailScreen(entry: entry)
                    } label: {
                        Text(verbatim: "Pravidlo \(rule) · \(entry.title)")
                            .font(.subheadline)
                            .foregroundStyle(Color.kartickyAccent)
                    }
                } else {
                    Text(verbatim: "Pravidlo \(rule)")
                        .font(.subheadline)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private extension InteractionNote.Kind {
    static let allSections: [Self] = [.outcome, .combat, .timing, .rule]

    var heading: LocalizedStringKey {
        switch self {
        case .outcome: "Co se stane"
        case .combat: "Souboj"
        case .timing: "Kdy a v jakém pořadí"
        case .rule: "Pravidla, která se uplatní"
        }
    }
}

// MARK: - Výběr karty

/// Výběr karty: celý Scryfall (i jména v jiných jazycích) nebo vlastní sbírka.
/// Výběr karty: bez dotazu karty ze sbírky, jinak hledání na Scryfallu (i v jiných jazycích).
struct InteractionCardPicker: View {
    let title: LocalizedStringKey
    let pick: (CardPrinting) -> Void

    init(title: LocalizedStringKey, pick: @escaping (CardPrinting) -> Void) {
        self.title = title
        self.pick = pick
    }

    init(side: InteractionSide, pick: @escaping (CardPrinting) -> Void) {
        self.init(title: side.title, pick: pick)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [CardPrinting] = []
    @State private var failed: String?
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    collectionSection
                } else if let failed {
                    ContentUnavailableView(
                        "Hledání se nepovedlo", systemImage: "wifi.exclamationmark", description: Text(verbatim: failed)
                    )
                        .listRowBackground(Color.clear)
                } else if results.isEmpty, !searching {
                    ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
                } else {
                    ForEach(results, id: \.id) { card in row(card) }
                }
            }
            .listStyle(.plain)
            .kartickyScreenBackground()
            .kartickyNavigationTitle(title)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Jméno karty"))
            .scrollDismissesKeyboard(.interactively)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zrušit") { dismiss() } }
            }
            .task(id: query) { await search() }
        }
    }

    /// Bez dotazu: karty ze sbírky (každá jednou), ať jde rychle vybrat, co máš u stolu.
    private var collectionCards: [CardPrinting] {
        var seen = Set<String>()
        return model.library.collection.map(\.card).filter { seen.insert($0.identity).inserted }.sorted { $0.name < $1.name }
    }

    @ViewBuilder private var collectionSection: some View {
        let cards = collectionCards
        if cards.isEmpty {
            ContentUnavailableView("Napiš jméno karty", systemImage: "magnifyingglass",
                                   description: Text("Hledá se ve všech kartách Magicu, i v češtině, italštině nebo němčině."))
                .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(cards, id: \.id) { card in row(card) }
            } header: {
                Text("Ze sbírky")
            }
        }
    }

    private func row(_ card: CardPrinting) -> some View {
        Button {
            pick(card)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                CardImage(CardSummary(entry: CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil)))
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: card.printedName ?? card.name).font(.body.weight(.semibold)).lineLimit(2)
                    Text(verbatim: card.typeLine).font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            failed = nil
            return
        }
        // Počkat, až se dopíše (Scryfall nechce dotaz na každé písmeno).
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            let found = try await ScryfallClient.shared.search(text, unique: .cards, multilingual: true)
            guard !Task.isCancelled else { return }
            results = found
            failed = nil
        } catch {
            guard !Task.isCancelled else { return }
            failed = error.localizedDescription
        }
    }
}

#if DEBUG
extension CardPrinting {
    /// Ukázkové karty se skutečným Oracle textem pro náhled a snímek „Dvě karty“.
    static func interactionSample(_ name: String) -> CardPrinting {
        var json: [String: JSONValue] = [
            "id": .string(name.lowercased()), "name": .string(name), "typeLine": .string("Instant"),
            "set": .string("sample"), "setName": .string("Sample")
        ]
        switch name {
        case "Murder":
            json["oracleText"] = .string("Destroy target creature.")
            json["colors"] = .array([.string("B")])
        case "Darksteel Colossus":
            json["typeLine"] = .string("Artifact Creature — Golem")
            json["oracleText"] = .string(
                "Trample, indestructible\nIf Darksteel Colossus would be put into a graveyard from anywhere, "
                    + "reveal Darksteel Colossus and shuffle it into its owner's library instead."
            )
            json["keywords"] = .array([.string("Trample"), .string("Indestructible")])
            json["power"] = .string("11")
            json["toughness"] = .string("11")
        default:
            json["oracleText"] = .string("Exile target creature. Its controller gains life equal to its power.")
            json["colors"] = .array([.string("W")])
        }
        return CardPrinting(json: json)
    }
}

#Preview("Dvě karty") {
    NavigationStack {
        CardInteractionScreen(mine: .interactionSample("Murder"), theirs: .interactionSample("Darksteel Colossus"), loadsRulings: false)
    }
    .environment(AppModel.preview())
    .tint(.kartickyAccent)
}
#endif
