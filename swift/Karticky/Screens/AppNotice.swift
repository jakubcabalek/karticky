import KartickyCore
import KartickyUI
import SwiftUI

/// Krátké hlášení nad spodní lištou: co se právě uložilo a kam („12 karet uloženo do Sbírky“) s jedním
/// tlačítkem (*Otevřít*, u smazání *Vrátit*). Posílá se přes `appLinks.notify` odkudkoli, i těsně před
/// zavřením obrazovky přes celý displej: ukazuje ho `RootView`, takže je vidět až po návratu do záložek.
struct AppNotice: Identifiable, Sendable {
    struct Action: Sendable {
        let title: String
        let run: @MainActor @Sendable () -> Void

        static func open(_ run: @escaping @MainActor @Sendable () -> Void) -> Action {
            Action(title: String(localized: "Otevřít"), run: run)
        }

        static func undo(_ run: @escaping @MainActor @Sendable () -> Void) -> Action {
            Action(title: String(localized: "Vrátit"), run: run)
        }
    }

    let id = UUID()
    let text: String
    var systemImage = "checkmark.circle.fill"
    var action: Action?

    init(_ text: String, systemImage: String = "checkmark.circle.fill", action: Action? = nil) {
        self.text = text
        self.systemImage = systemImage
        self.action = action
    }
}

/// Vzhled hlášení. Samo zmizí po pár sekundách (`RootView`), ťuknutí na text ho zavře hned.
struct NoticeBar: View {
    let notice: AppNotice
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: notice.systemImage)
                    .foregroundStyle(Color.kartickyPositive)
                    .accessibilityHidden(true)
                Text(verbatim: notice.text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: close)
            if let action = notice.action {
                Button {
                    close()
                    action.run()
                } label: {
                    Text(verbatim: action.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.kartickyAccent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.kartickySurfaceRaised)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.kartickyHairline, lineWidth: 1))
                .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.15), radius: 14, y: 6)
        }
        .padding(.horizontal, 12)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Přidaná karta

extension AppLinks {
    /// „Přidáno do Sbírky: Sol Ring“, *Otevřít* vede na ten řádek (Sbírka) nebo na seznam Chci.
    @MainActor func added(_ card: CardPrinting, to list: LibraryList, finish: Finish = .nonfoil) {
        let name = card.printedName ?? card.name
        let links = self
        switch list {
        case .collection:
            let route = CollectionRoute.entry(entryKey(card.id, finish))
            notify(AppNotice(String(localized: "Přidáno do Sbírky: \(name)"), action: .open { links.openCollection(route) }))
        case .wishlist:
            notify(AppNotice(String(localized: "Přidáno do Chci: \(name)"), action: .open { links.openCollection(.wishlist) }))
        }
    }
}

// MARK: - Mazání s možností vrátit

extension AppModel {
    /// Smazání řádku bez ptaní: v hlášení jde vzít zpátky.
    func removeWithUndo(_ entry: CardEntry, from list: LibraryList, links: AppLinks) {
        remove(entry.key, from: list)
        let name = entry.card.printedName ?? entry.card.name
        let text = list == .collection
            ? String(localized: "Smazáno ze Sbírky: \(name)") : String(localized: "Smazáno z Chci: \(name)")
        links.notify(AppNotice(text, systemImage: "trash", action: .undo { [weak self] in self?.putBack(entry, to: list) }))
    }

    /// Vrátí smazaný řádek se vším, co měl (šanon, stav, cílová cena). Datum přidání je „teď“: starší by
    /// synchronizace podle záznamu o smazání zase zahodila (`mergeLibraries`).
    func putBack(_ entry: CardEntry, to list: LibraryList) {
        var restored = entry
        restored.addedAt = now
        update(list) { entries in
            guard let index = entries.firstIndex(where: { $0.key == entry.key }) else { return entries + [restored] }
            var result = entries
            result[index].quantity += entry.quantity
            return result
        }
    }
}

#if DEBUG
#Preview("Hlášení") {
    VStack(spacing: 12) {
        NoticeBar(notice: AppNotice("12 karet uloženo do Sbírky", action: .open {})) {}
        NoticeBar(notice: AppNotice("Counterspell smazán ze Sbírky", systemImage: "trash", action: .undo {})) {}
    }
    .frame(maxHeight: .infinity)
    .kartickyScreenBackground()
}
#endif
