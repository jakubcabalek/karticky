import KartickyUI
import SwiftUI

struct RulesScreen: View {
    private let reference = RulesReference.bundled
    @State private var query = ""

    var body: some View {
        List {
            if let reference {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    contents(reference)
                } else {
                    let matches = reference.search(query)
                    if matches.isEmpty {
                        ContentUnavailableView.search(text: query)
                    } else {
                        ForEach(matches) { entry in
                            RulesEntryLink(entry: entry)
                        }
                    }
                }
            } else {
                ContentUnavailableView("Encyklopedii se nepodařilo načíst", systemImage: "book.closed")
                sourceLinks
            }
        }
        .kartickyList()
        .kartickyNavigationTitle("Pravidla")
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Schopnost, pojem nebo číslo pravidla")
        .scrollDismissesKeyboard(.interactively)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    @ViewBuilder private func contents(_ reference: RulesReference) -> some View {
        ScreenHeader("Pravidla", lore: "Encyklopedie Magicu česky", compact: true)
            .kartickyHeaderRow()
        Section {
            NavigationLink {
                CardInteractionScreen()
            } label: {
                Label("Jak se potkají dvě karty", systemImage: "arrow.left.arrow.right")
            }
            .kartickyRow()
        } header: {
            Ornament("U stolu")
        } footer: {
            Text("Vyber svoji a soupeřovu kartu a uvidíš, jak se spolu vyhodnotí.")
        }
        Section {
            ForEach(RulesCategory.allCases, id: \.self) { category in
                NavigationLink {
                    RulesCategoryScreen(category: category, reference: reference)
                } label: {
                    Label(category.title, systemImage: category.symbol)
                }
                .kartickyRow()
            }
        } header: {
            Ornament("Encyklopedie")
        }
        sourceLinks
    }

    private var sourceLinks: some View {
        Section {
            if let url = RulesReference.officialRulesURL {
                Link(destination: url) { Label("Úplná pravidla v angličtině", systemImage: "arrow.up.right.square") }
            }
            if let url = RulesReference.formatsURL {
                Link(destination: url) { Label("Herní formáty", systemImage: "rectangle.stack") }
            }
            if let url = RulesReference.bansURL {
                Link(destination: url) { Label("Zakázané a omezené karty", systemImage: "list.bullet") }
            }
        } header: {
            Ornament("Wizards of the Coast")
        } footer: {
            Text("Čísla pravidel vycházejí z vydání ze 6. listopadu 2026.")
        }
        .kartickyRow()
    }
}

private struct RulesCategoryScreen: View {
    let category: RulesCategory
    let reference: RulesReference
    @State private var query = ""

    var body: some View {
        let matches = reference.search(query, in: category)
        let sections = matches.map(\.section).reduce(into: [String]()) { result, name in
            if !result.contains(name) { result.append(name) }
        }
        let grouped = Dictionary(grouping: matches, by: \.section)
        List {
            ScreenHeader(category.title, compact: true)
                .kartickyHeaderRow()
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            }
            ForEach(sections, id: \.self) { section in
                Section {
                    ForEach(grouped[section] ?? []) { entry in
                        RulesEntryLink(entry: entry)
                    }
                } header: {
                    if !section.isEmpty { Ornament(category.heading(for: section)) }
                }
            }
        }
        .kartickyList()
        .kartickyNavigationTitle(category.title)
        .searchable(text: $query, prompt: "Hledat v této sekci")
        .scrollDismissesKeyboard(.interactively)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }
}

private struct RulesEntryLink: View {
    let entry: RulesEntry

    /// „Pravidlo 702.32 · od roku 2000“.
    private var subtitle: String? {
        var parts: [String] = []
        if !entry.rule.isEmpty { parts.append(String(localized: "Pravidlo \(entry.rule)")) }
        if let origin = entry.origin { parts.append(String(localized: "od roku \(origin.year)")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationLink {
            RulesDetailScreen(entry: entry)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.title)
                    .foregroundStyle(Color.kartickyHeading)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
            .padding(.vertical, 4)
        }
        .kartickyRow()
    }
}

struct RulesDetailScreen: View {
    let entry: RulesEntry

    var body: some View {
        List {
            ScreenHeader(verbatim: entry.title, compact: true)
                .kartickyHeaderRow()
            Section {
                if let explanation = entry.explanation {
                    Text(verbatim: explanation)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .kartickyRow()

            if let origin = entry.origin {
                Section {
                    LabeledContent("Poprvé na kartě") {
                        Text(verbatim: origin.card)
                    }
                    LabeledContent("Edice") {
                        Text(verbatim: "\(origin.set) (\(origin.code.uppercased()))")
                    }
                    LabeledContent("Vyšla") {
                        Text(verbatim: origin.czechDate)
                    }
                } header: {
                    Ornament("Kdy a kde")
                } footer: {
                    Text("Nejstarší papírová karta s touto schopností podle dnešního textu karet (Scryfall). "
                        + "Starší karty mohly schopnost dostat zpětně, když dostala jméno.")
                }
                .kartickyRow()
            }

            if let url = entry.officialURL, !entry.rule.isEmpty {
                Section {
                    Link(destination: url) {
                        Label("Oficiální pravidlo \(entry.rule)", systemImage: "arrow.up.right.square")
                    }
                }
                .kartickyRow()
            }
        }
        .kartickyList()
        .kartickyNavigationTitle("Pravidla")
    }
}

@MainActor private extension RulesCategory {
    var title: LocalizedStringKey {
        switch self {
        case .guide: "Jak se hraje"
        case .ability: "Klíčové schopnosti"
        case .action: "Klíčové herní akce"
        case .term: "Další herní pojmy"
        case .index: "Rejstřík pravidel"
        }
    }

    var symbol: String {
        switch self {
        case .guide: "book"
        case .ability: "sparkles"
        case .action: "hand.tap"
        case .term: "text.book.closed"
        case .index: "list.number"
        }
    }

    func heading(for section: String) -> LocalizedStringKey {
        guard self == .index else { return LocalizedStringKey(section) }
        return Self.indexHeadings[section] ?? LocalizedStringKey(section)
    }

    static let indexHeadings: [String: LocalizedStringKey] = [
        "1": "1 · Herní pojmy",
        "2": "2 · Části karty",
        "3": "3 · Typy karet",
        "4": "4 · Zóny",
        "5": "5 · Struktura tahu",
        "6": "6 · Kouzla, schopnosti a efekty",
        "7": "7 · Další pravidla",
        "8": "8 · Hra více hráčů",
        "9": "9 · Herní varianty"
    ]
}

#Preview("Pravidla") {
    NavigationStack {
        RulesScreen()
    }
    .tint(.kartickyAccent)
}
