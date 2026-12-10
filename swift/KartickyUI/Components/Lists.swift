import SwiftUI

// Společná pravidla vzhledu (docs/redesign/README.md): jeden titulek v obsahu (ScreenHeader),
// v navigační liště jen tlačítka; seznamy v barvě zlacených panelů se zlatou linkou mezi řádky;
// nadpisy sekcí jako `Ornament`; přepínače jako zlatá segmentová kapsle.
// Chování (swipe, výběr, přístupnost) zůstává systémové.

// MARK: - Řádky

/// Pozadí řádku seznamu v barvě zlaceného panelu (`#1D1610 → #130E0A`, ve světlém režimu pergamen).
public struct KartickyRowBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        let dark = scheme == .dark
        LinearGradient(
            colors: dark ? [Color(hex: 0x1D1610), Color(hex: 0x17110C)] : [Color(hex: 0xFFFBF1), Color(hex: 0xF9F0DC)],
            startPoint: .top, endPoint: .bottom
        )
    }
}

public extension View {
    /// Řádek seznamu jako zlacený panel: teplé pozadí a zlatá linka mezi řádky (13 %).
    /// Dává se na řádek, `ForEach` nebo celou `Section`.
    func kartickyRow() -> some View {
        listRowBackground(KartickyRowBackground())
            .listRowSeparatorTint(Color(hex: 0xD9A653, opacity: 0.13))
    }

    /// Řádek bez pozadí (titulek, souhrn, tlačítko přes celou šířku, panel uvnitř seznamu).
    func kartickyClearRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// `ScreenHeader` jako první řádek seznamu: bez pozadí, zarovnaný s okrajem sekcí.
    func kartickyHeaderRow() -> some View {
        kartickyClearRow()
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
    }

    /// Seznam se sekcemi na pozadí obrazovky se září (místo systémového šedého).
    func kartickyList() -> some View {
        listStyle(.insetGrouped)
            .kartickyScreenBackground()
    }
}

// MARK: - Titulek v navigační liště

public extension View {
    /// Podobrazovka nebo list s titulkem v obsahu (`ScreenHeader(…, compact: true)`):
    /// `navigationTitle` zůstává kvůli tlačítku Zpět, v liště se ale neukazuje,
    /// ať se titulek neopakuje dvakrát (v liště jen tlačítka).
    func kartickyNavigationTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            }
    }

    /// Titulek z dat (jméno šanonu, edice, karty), nepřekládá se.
    func kartickyNavigationTitle(verbatim title: String) -> some View {
        navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            }
    }
}

// MARK: - Segmentová kapsle

/// Přepínač období nebo zobrazení: tmavá kapsle se zlatým okrajem, vybraný segment ve zlatém
/// přechodu (místo systémového `.segmented`). Každý segment je tlačítko s rolí „vybráno“.
public struct KartickySegmented<Value: Hashable>: View {
    @Binding private var selection: Value
    private let options: [(value: Value, title: Text)]

    public init(selection: Binding<Value>, options: [(Value, LocalizedStringKey)]) {
        _selection = selection
        self.options = options.map { (value: $0.0, title: Text($0.1)) }
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                segment(options[index])
            }
        }
        .padding(3)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.kartickyChip)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.kartickyGoldLine, lineWidth: 1)
                )
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func segment(_ option: (value: Value, title: Text)) -> some View {
        let selected = option.value == selection
        return Button {
            selection = option.value
        } label: {
            option.title
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color(hex: 0x241708) : Color.kartickyLore)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected { GoldFill(cornerRadius: 9) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
