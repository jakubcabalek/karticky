import KartickyUI
import SwiftUI

/// Záložky aplikace. Systémová lišta je skrytá a místo ní je vlastní zlacená:
/// kapsle se čtyřmi záložkami a vedle ní kulaté tlačítko Skenovat jako zlatý drahokam
/// s prstencem (docs/swiftui-design.md, „Navigace“; docs/redesign/Main.dc.html).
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
    /// Kolikrát uživatel ťukl na záložku, na které už byl (`tabReselected`).
    @State private var reselected: [AppTab: Int] = [:]

    init(tab: AppTab = .collection, scanning: Bool = false) {
        _tab = State(initialValue: tab)
        _scanning = State(initialValue: scanning)
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab(AppTab.collection.title, systemImage: AppTab.collection.systemImage, value: AppTab.collection) {
                CollectionScreen().inTab(.collection, reselected)
            }
            Tab(AppTab.decks.title, systemImage: AppTab.decks.systemImage, value: AppTab.decks) {
                DecksScreen(openDeck: $deckToOpen).inTab(.decks, reselected)
            }
            Tab(AppTab.game.title, systemImage: AppTab.game.systemImage, value: AppTab.game) {
                GameHubScreen().inTab(.game, reselected)
            }
            Tab(AppTab.search.title, systemImage: AppTab.search.systemImage, value: AppTab.search) {
                SearchScreen().inTab(.search, reselected)
            }
        }
        // Lišta leží přes obsah. `safeAreaInset` na TabView se do záložek nepropíše (každá má
        // vlastní UIKit kontejner), takže poslední řádky seznamů zůstávaly pod lištou; místo pro ni
        // si proto drží každá záložka sama (`appTabBarClearance`).
        .overlay(alignment: .bottom) {
            // Při psaní se lišta schová: nad klávesnicí by zakrývala výsledky hledání.
            if !keyboardVisible {
                AppTabBar(selection: selection) { scanning = true }
                    .ignoresSafeArea(.keyboard, edges: .bottom)
                    .transition(.opacity)
            }
        }
        .trackingKeyboard($keyboardVisible)
        .tint(.kartickyAccent)
        .environment(\.appLinks, links)
        .fullScreenCover(isPresented: $scanning) {
            ScanScreen()
        }
        .sensoryFeedback(.selection, trigger: tab)
    }

    /// Ťuknutí na vybranou záložku ji vrátí na začátek (jako systémová lišta).
    private var selection: Binding<AppTab> {
        Binding(get: { tab }, set: { item in
            if item == tab { reselected[item, default: 0] += 1 }
            tab = item
        })
    }

    private var links: AppLinks {
        AppLinks(
            openDeck: { id in
                deckToOpen = id
                tab = .decks
            },
            search: {
                reselected[.search, default: 0] += 1
                tab = .search
            },
            scan: { scanning = true }
        )
    }
}

private extension View {
    /// Společné nastavení obrazovky v záložce: bez systémové lišty, s místem pro naši.
    func inTab(_ tab: AppTab, _ reselected: [AppTab: Int]) -> some View {
        toolbar(.hidden, for: .tabBar)
            .appTabBarClearance()
            .environment(\.tabReselected, reselected[tab] ?? 0)
    }
}

extension View {
    /// Místo pro spodní lištu: obsah záložky (i obrazovky otevřené v ní) se dá doscrollovat nad lištu.
    /// `safeAreaInset` by se do ScrollView pod NavigationStackem nedostal (ověřeno v simulátoru:
    /// spodní inset zůstal 34 pt, jen home indicator); okraj obsahu přes prostředí ano.
    func appTabBarClearance() -> some View {
        contentMargins(.bottom, AppTabBar.height, for: .scrollContent)
    }
}

/// Spodní lišta: zlacená kapsle záložek + drahokam Skenovat. Pod lištou obsah mizí do pozadí.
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
                    .overlay(Capsule().fill(scheme == .dark ? Color(hex: 0x18120D, opacity: 0.82) : Color(hex: 0xFFF8EA, opacity: 0.8)))
                    .overlay(Capsule().strokeBorder(Color(hex: 0xD9A653, opacity: 0.4), lineWidth: 1))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.12), radius: 12, y: 6)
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
                colors: [Color(hex: scheme == .dark ? 0x0D0A08 : 0xF4EBD8, opacity: 0), Color(hex: scheme == .dark ? 0x0D0A08 : 0xF4EBD8)],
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
            .foregroundStyle(selected ? Color.kartickyAccent : Color(light: 0x6E6250, dark: 0x9C8E78))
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

/// Tlačítko Skenovat: zlatý drahokam (radiální přechod `#F6DDA0 → #C9923F → #7A5320`)
/// s tmavou mezerou a zlatým prstencem.
struct ScanGem: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "viewfinder")
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(Color(hex: 0x241708))
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: Color(hex: 0xF6DDA0), location: 0),
                            .init(color: Color(hex: 0xC9923F), location: 0.55),
                            .init(color: Color(hex: 0x7A5320), location: 1)
                        ],
                        center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.75
                    ))
            }
            .padding(3)
            .background(Circle().fill(Color(hex: 0x1A130C)))
            .overlay(Circle().strokeBorder(Color(hex: 0xD9A653, opacity: 0.7), lineWidth: 1))
            .shadow(color: Color(hex: 0xD9A653, opacity: 0.45), radius: 14, y: 6)
            .padding(-3)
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
