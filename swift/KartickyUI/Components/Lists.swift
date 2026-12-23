import SwiftUI

// Společná pravidla vzhledu (docs/swiftui-design.md): jeden titulek v obsahu (ScreenHeader),
// v navigační liště jen tlačítka; seznamy v barvě panelů s vlasovou linkou mezi řádky;
// nadpisy sekcí jako `Ornament`; přepínače jako segmentová kapsle.
// Chování (swipe, výběr, přístupnost) zůstává systémové.

// MARK: - Řádky

/// Pozadí řádku seznamu: stejná plocha jako panel.
public struct KartickyRowBackground: View {
    public init() {}

    public var body: some View {
        Color.kartickySurface
    }
}

public extension View {
    /// Řádek seznamu jako panel: plocha a vlasová linka mezi řádky.
    /// Dává se na řádek, `ForEach` nebo celou `Section`.
    func kartickyRow() -> some View {
        listRowBackground(KartickyRowBackground())
            .listRowSeparatorTint(Color.kartickyHairline)
    }

    /// Řádek bez pozadí (titulek, souhrn, tlačítko přes celou šířku, panel uvnitř seznamu).
    func kartickyClearRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// `ScreenHeader` jako první řádek seznamu: bez pozadí, zarovnaný s okrajem sekcí.
    /// `plain`: seznam s `.listStyle(.plain)` nemá okraj sekcí, titulek proto nechává systémové odsazení řádku a lícuje s nimi.
    func kartickyHeaderRow(plain: Bool = false) -> some View {
        kartickyClearRow()
            .listRowInsets(plain ? nil : EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
    }

    /// Linka pod řádkem začne na levém okraji tohoto prvku. Bez toho si ji systém zarovná
    /// podle textu v `Label` (popisek tlačítka, „V Chci“) a začíná uprostřed řádku.
    func kartickySeparatorLeading() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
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

/// Přepínač období nebo zobrazení: plocha s vybraným segmentem o stupeň výš, který se mezi
/// volbami přesouvá (místo systémového `.segmented`). Každý segment je tlačítko s rolí „vybráno“.
public struct KartickySegmented<Value: Hashable>: View {
    @Binding private var selection: Value
    private let options: [(value: Value, title: Text)]

    @Namespace private var thumb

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
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.kartickySurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.kartickyHairline, lineWidth: 1)
                )
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func segment(_ option: (value: Value, title: Text)) -> some View {
        let selected = option.value == selection
        return Button {
            withAnimation(.snappy(duration: 0.22)) { selection = option.value }
        } label: {
            option.title
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.kartickyHeading : Color.kartickyLore)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.kartickySurfaceRaised)
                            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                            .matchedGeometryEffect(id: "thumb", in: thumb)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
