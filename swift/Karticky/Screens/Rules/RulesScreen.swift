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
        .listStyle(.insetGrouped)
        .kartickyScreenBackground()
        .navigationTitle("Pravidla")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Schopnost, pojem nebo číslo pravidla")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    @ViewBuilder private func contents(_ reference: RulesReference) -> some View {
        Section {
            ForEach(RulesCategory.allCases, id: \.self) { category in
                NavigationLink {
                    RulesCategoryScreen(category: category, reference: reference)
                } label: {
                    Label(category.title, systemImage: category.symbol)
                }
                .listRowBackground(Color.kartickyChip)
            }
        } header: {
            Text("Encyklopedie")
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
            Text("Wizards of the Coast")
        } footer: {
            Text("Čísla pravidel vycházejí z vydání ze 6. listopadu 2026.")
        }
        .listRowBackground(Color.kartickyChip)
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
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            }
            ForEach(sections, id: \.self) { section in
                Section {
                    ForEach(grouped[section] ?? []) { entry in
                        RulesEntryLink(entry: entry)
                    }
                } header: {
                    if !section.isEmpty { Text(category.heading(for: section)) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .kartickyScreenBackground()
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Hledat v této sekci")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }
}

private struct RulesEntryLink: View {
    let entry: RulesEntry

    var body: some View {
        NavigationLink {
            RulesDetailScreen(entry: entry)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.title)
                    .foregroundStyle(Color.kartickyHeading)
                if !entry.rule.isEmpty {
                    Text("Pravidlo \(entry.rule)")
                        .font(.subheadline)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(Color.kartickyChip)
    }
}

private struct RulesDetailScreen: View {
    let entry: RulesEntry

    var body: some View {
        List {
            Section {
                Text(verbatim: entry.title)
                    .font(.title2.bold())
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                if let explanation = entry.explanation {
                    Text(verbatim: explanation)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .listRowBackground(Color.kartickyChip)

            if let url = entry.officialURL, !entry.rule.isEmpty {
                Section {
                    Link(destination: url) {
                        Label("Oficiální pravidlo \(entry.rule)", systemImage: "arrow.up.right.square")
                    }
                }
                .listRowBackground(Color.kartickyChip)
            }
        }
        .listStyle(.insetGrouped)
        .kartickyScreenBackground()
        .navigationTitle("Pravidla")
        .navigationBarTitleDisplayMode(.inline)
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
