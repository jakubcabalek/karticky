import KartickyUI
import SwiftUI

/// Záložky aplikace. Systémová lišta je skrytá a místo ní je vlastní: skleněná kapsle
/// se čtyřmi záložkami a vedle ní kulaté tlačítko Skenovat v barvě jiskry
/// (docs/swiftui-design.md, „Navigace“).
/// Na iPadu je místo ní postranní lišta (`AppSideRail`), ať výška displeje patří obsahu.
/// Wishlist je seznam „Chci“ ve Sbírce. Hra je rozcestník (`GameHubScreen`): počítadlo životů,
/// kostky, pravidla, statistiky a draft; erb s nastavením je na všech čtyřech záložkách.
enum AppTab: String, CaseIterable, Hashable {
    case collection, decks, game, search

    var title: LocalizedStringKey {
        switch self {
        case .collection: "Sbírka"
        case .decks: "Balíčky"
        case .game: "Hra"
        case .search: "Hledat"
        }
    }

    var systemImage: String {
        switch self {
        case .collection: "square.grid.2x2"
        case .decks: "rectangle.portrait.on.rectangle.portrait"
        case .game: "dice"
        case .search: "magnifyingglass"
        }
    }
}

struct RootView: View {
    @State private var tab: AppTab
    @State private var scanning: Bool
    @State private var keyboardVisible = false
    /// Balíček, který mají Balíčky otevřít (draft ze záložky Hra ho právě uložil).
    @State private var deckToOpen: String?
    /// Místo ve Sbírce, které má Sbírka otevřít (prázdný seznam = její začátek).
    @State private var collectionToOpen: [CollectionRoute]?
    /// Co se právě uložilo a kam.
    @State private var notice: AppNotice?
    /// Kolikrát uživatel ťukl na záložku, na které už byl (`tabReselected`).
    @State private var reselected: [AppTab: Int] = [:]
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// iPad přes celý displej nebo v širokém okně; v úzkém okně má aplikace lištu jako telefon.
    private var usesRail: Bool { sizeClass == .regular }

    init(tab: AppTab = .collection, scanning: Bool = false) {
        _tab = State(initialValue: tab)
        _scanning = State(initialValue: scanning)
    }

    var body: some View {
        HStack(spacing: 0) {
            if usesRail {
                AppSideRail(selection: selection) { scanning = true }
                    .ignoresSafeArea(.keyboard)
            }
            // Lišta je vedle záložek, ne kolem nich: změna šířky okna tak nezahodí rozdělanou práci.
            tabs
        }
        .task(id: notice?.id) {
            guard let notice else { return }
            AccessibilityNotification.Announcement(notice.text).post()
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { show(nil) }
        }
        .trackingKeyboard($keyboardVisible)
        .tint(.kartickyAccent)
        .environment(\.appLinks, links)
        .fullScreenCover(isPresented: $scanning) {
            // Vložená obrazovka prostředí záložek nezdědí, odkazy dostane zvlášť.
            ScanScreen().environment(\.appLinks, links)
        }
        .sensoryFeedback(.selection, trigger: tab)
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab(AppTab.collection.title, systemImage: AppTab.collection.systemImage, value: AppTab.collection) {
                CollectionScreen(openPath: $collectionToOpen).inTab(.collection, reselected, bottomBar: !usesRail)
            }
            Tab(AppTab.decks.title, systemImage: AppTab.decks.systemImage, value: AppTab.decks) {
                DecksScreen(openDeck: $deckToOpen).inTab(.decks, reselected, bottomBar: !usesRail)
            }
            Tab(AppTab.game.title, systemImage: AppTab.game.systemImage, value: AppTab.game) {
                GameHubScreen().inTab(.game, reselected, bottomBar: !usesRail)
            }
            Tab(AppTab.search.title, systemImage: AppTab.search.systemImage, value: AppTab.search) {
                SearchScreen().inTab(.search, reselected, bottomBar: !usesRail)
            }
        }
        // Lišta leží přes obsah. `safeAreaInset` na TabView se do záložek nepropíše (každá má
        // vlastní UIKit kontejner), takže poslední řádky seznamů zůstávaly pod lištou; místo pro ni
        // si proto drží každá záložka sama (`appTabBarClearance`).
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                if let notice {
                    NoticeBar(notice: notice) { show(nil) }
                        .id(notice.id)
                        .frame(maxWidth: 560)
                        .padding(.bottom, usesRail ? 16 : 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                // Při psaní se lišta schová: nad klávesnicí by zakrývala výsledky hledání.
                if !keyboardVisible && !usesRail {
                    AppTabBar(selection: selection) { scanning = true }
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                        .transition(.opacity)
                }
            }
        }
    }

    /// Ťuknutí na vybranou záložku ji vrátí na začátek (jako systémová lišta).
    private var selection: Binding<AppTab> {
        Binding(get: { tab }, set: { item in
            if item == tab { reselected[item, default: 0] += 1 }
            tab = item
        })
    }

    private func show(_ notice: AppNotice?) {
        withAnimation(.snappy(duration: 0.3)) { self.notice = notice }
    }

    private var links: AppLinks {
        AppLinks(
            openDeck: { id in
                deckToOpen = id
                tab = .decks
            },
            openCollection: { route in
                collectionToOpen = route.map { [$0] } ?? []
                tab = .collection
            },
            search: {
                reselected[.search, default: 0] += 1
                tab = .search
            },
            scan: { scanning = true },
            notify: { show($0) }
        )
    }
}

private extension View {
    /// Společné nastavení obrazovky v záložce: bez systémové lišty, s místem pro naši.
    func inTab(_ tab: AppTab, _ reselected: [AppTab: Int], bottomBar: Bool) -> some View {
        toolbar(.hidden, for: .tabBar)
            .appTabBarClearance(bottomBar ? AppTabBar.height : 0)
            .environment(\.tabReselected, reselected[tab] ?? 0)
    }
}

extension View {
    /// Místo pro spodní lištu: obsah záložky (i obrazovky otevřené v ní) se dá doscrollovat nad lištu.
    /// `safeAreaInset` by se do ScrollView pod NavigationStackem nedostal (ověřeno v simulátoru:
    /// spodní inset zůstal 34 pt, jen home indicator); okraj obsahu přes prostředí ano.
    func appTabBarClearance(_ height: CGFloat = AppTabBar.height) -> some View {
        contentMargins(.bottom, height, for: .scrollContent)
    }
}

/// Spodní lišta: skleněná kapsle záložek + tlačítko Skenovat. Pod lištou obsah mizí do pozadí.
struct AppTabBar: View {
    @Binding var selection: AppTab
    let scan: () -> Void
    @Environment(\.colorScheme) private var scheme
    /// Pevná velikost jako systémová lišta (ta s písmem také neroste).
    private static let barHeight: CGFloat = 62
    private static let topPadding: CGFloat = 8
    private static let bottomPadding: CGFloat = 4
    /// Celá výška lišty nad spodní bezpečnou oblastí (kapsle + odsazení).
    static let height = barHeight + topPadding + bottomPadding
    private var barHeight: CGFloat { Self.barHeight }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.self) { item in
                    tabButton(item)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: barHeight)
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(scheme == .dark ? Color(hex: 0x1C1F27, opacity: 0.8) : Color(hex: 0xFFFFFF, opacity: 0.82)))
                    .overlay(Capsule().strokeBorder(Color.kartickyHairline, lineWidth: 1))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.12), radius: 14, y: 8)
            }

            Button(action: scan) {
                ScanGem(size: barHeight)
            }
            .buttonStyle(.plain)
            .accessibilityShowsLargeContentViewer {
                Label("Skenovat", systemImage: "viewfinder")
            }
            .accessibilityLabel("Skenovat kartu")
        }
        .padding(.horizontal, 12)
        .padding(.top, Self.topPadding)
        .padding(.bottom, Self.bottomPadding)
        .background {
            // Obsah pod lištou mizí do pozadí (jako v návrhu).
            LinearGradient(
                colors: [Color.kartickyBackground.opacity(0), Color.kartickyBackground],
                startPoint: .top, endPoint: .bottom
            )
            .padding(.top, -28)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        // Jako systémová lišta: písmo roste jen do xxLarge, větší ukáže podržení (Large Content Viewer).
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func tabButton(_ item: AppTab) -> some View {
        let selected = item == selection
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selection = item }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.systemImage)
                    .symbolVariant(selected ? .fill : .none)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 24)
                Text(item.title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? Color.kartickyHeading : Color.kartickyMuted)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer {
            Label(item.title, systemImage: item.systemImage)
        }
        .accessibilityLabel(Text(item.title))
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// Postranní lišta na iPadu: záložky nahoře pod sebou, Skenovat dole u palce.
/// S klávesnicí přepíná ⌘1 až ⌘4.
struct AppSideRail: View {
    @Binding var selection: AppTab
    let scan: () -> Void

    static let width: CGFloat = 92

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { index, item in
                tabButton(item).keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Spacer(minLength: 12)
            Button(action: scan) {
                VStack(spacing: 8) {
                    ScanGem(size: 62)
                    Text("Skenovat").font(.caption2.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                }
            }
            .buttonStyle(.plain)
            .accessibilityShowsLargeContentViewer { Label("Skenovat", systemImage: "viewfinder") }
            .accessibilityLabel("Skenovat kartu")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 8)
        .padding(.vertical, 16)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background {
            Color.kartickySurface
                .overlay(alignment: .trailing) { Color.kartickyHairline.frame(width: 1) }
                .ignoresSafeArea()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func tabButton(_ item: AppTab) -> some View {
        let selected = item == selection
        return Button { selection = item } label: {
            VStack(spacing: 4) {
                Image(systemName: item.systemImage)
                    .symbolVariant(selected ? .fill : .none)
                    .font(.system(size: 21, weight: .medium))
                    .frame(height: 26)
                Text(item.title).font(.caption2.weight(.semibold))
            }
            .foregroundStyle(selected ? Color.kartickyHeading : Color.kartickyMuted)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background {
                if selected { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.kartickySurfaceRaised) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityShowsLargeContentViewer { Label(item.title, systemImage: item.systemImage) }
        .accessibilityLabel(Text(item.title))
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// Tlačítko Skenovat: kruh v přechodu jiskry se září pod sebou. Jediný barevný prvek lišty.
struct ScanGem: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "viewfinder")
            .font(.system(size: 25, weight: .bold))
            .foregroundStyle(Color.kartickyOnAccent)
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(LinearGradient(
                        stops: [
                            .init(color: .kartickyAccentBright, location: 0),
                            .init(color: .kartickyAccentFill, location: 0.6),
                            .init(color: Color(hex: 0xF0452E), location: 1)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .overlay(Circle().strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.5), .clear], startPoint: .top, endPoint: .center), lineWidth: 1
                    ))
            }
            .shadow(color: Color.kartickyAccentFill.opacity(0.55), radius: 14, y: 7)
            .contentShape(Circle())
    }
}

#if DEBUG
#Preview("Sbírka") { RootView().environment(AppModel.preview()).environment(GameModel.preview()).environment(StatsModel.preview()) }
#Preview("Balíčky") {
    RootView(tab: .decks).environment(AppModel.preview()).environment(GameModel.preview()).environment(StatsModel.preview())
}
#Preview("Hra") {
    RootView(tab: .game).environment(AppModel.preview()).environment(GameModel.preview()).environment(StatsModel.preview())
}
#Preview("Hledat") {
    RootView(tab: .search).environment(AppModel.preview()).environment(GameModel.preview()).environment(StatsModel.preview())
}
#endif
