import SwiftUI

// Fantasy povrch nad systémovým ovládáním (docs/swiftui-design.md, „Zásady“): pozadí se září,
// titulek v Cinzelu s lore podtitulkem, zlacené panely, ornament, zlatá tlačítka a kapsle.

// MARK: - Pozadí

/// Pozadí obrazovky: téměř černé teplé s jemnou zlatavou září nahoře (`#2E2014` → `#0D0A08`),
/// ve světlém režimu pergamen.
public struct KartickyBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        let dark = scheme == .dark
        Rectangle()
            .fill(Color(hex: dark ? 0x0D0A08 : 0xF4EBD8))
            .overlay {
                GeometryReader { proxy in
                    // CSS: radial-gradient(120% 55% at 50% -8%, #2E2014, #0D0A08 62%)
                    let width = proxy.size.width
                    Ellipse()
                        .fill(RadialGradient(
                            colors: [Color(hex: dark ? 0x2E2014 : 0xFFF8E8), Color(hex: dark ? 0x2E2014 : 0xFFF8E8, opacity: 0)],
                            center: .center, startRadius: 0, endRadius: width * 0.62
                        ))
                        .frame(width: width * 1.6, height: width * 1.1)
                        .position(x: width / 2, y: -width * 0.08)
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

public extension View {
    /// Pozadí obrazovky se září; seznamy ztratí své systémové šedé pozadí.
    func kartickyScreenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background { KartickyBackground() }
    }
}

// MARK: - Titulek

/// Titulek obrazovky v Cinzelu, pod ním nejvýš jeden lore podtitulek v kurzívě,
/// vpravo volitelný prvek (erb profilu, tlačítko). Hlavní záložky mají 32 pt, podobrazovky
/// a listy `compact` 28 pt; v navigační liště se titulek neopakuje (`kartickyNavigationTitle`).
public struct ScreenHeader<Trailing: View>: View {
    private let title: Text
    private let lore: Text?
    private let compact: Bool
    private let trailing: Trailing

    public init(
        _ title: LocalizedStringKey, lore: LocalizedStringKey? = nil, compact: Bool = false,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(title: Text(title), lore: lore.map { Text($0) }, compact: compact, trailing: trailing)
    }

    /// Titulek z dat (jméno šanonu, edice, karty), nepřekládá se.
    public init(
        verbatim title: String, lore: LocalizedStringKey? = nil, compact: Bool = false,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(title: Text(verbatim: title), lore: lore.map { Text($0) }, compact: compact, trailing: trailing)
    }

    public init(title: Text, lore: Text? = nil, compact: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.lore = lore
        self.compact = compact
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                title
                    .font(.cinzel(compact ? 28 : 32, relativeTo: compact ? .title : .largeTitle))
                    .tracking(0.4)
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                    .minimumScaleFactor(0.6)
                    .lineLimit(compact ? 2 : 1)
                if let lore {
                    lore
                        .font(.lore(17))
                        .foregroundStyle(Color.kartickyLore)
                }
            }
            Spacer(minLength: 0)
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public extension ScreenHeader where Trailing == EmptyView {
    init(_ title: LocalizedStringKey, lore: LocalizedStringKey? = nil, compact: Bool = false) {
        self.init(title, lore: lore, compact: compact) { EmptyView() }
    }

    init(verbatim title: String, lore: LocalizedStringKey? = nil, compact: Bool = false) {
        self.init(verbatim: title, lore: lore, compact: compact) { EmptyView() }
    }
}

/// Erb s iniciálami nebo symbolem (profil vpravo nahoře ve Sbírce).
public struct Crest: View {
    private let systemImage: String

    public init(systemImage: String = "person.fill") {
        self.systemImage = systemImage
    }

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color(hex: 0xF0CF8A))
            .frame(width: 44, height: 44)
            .background {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0x4A3826), Color(hex: 0x1C140D)],
                        center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 26
                    ))
                    .overlay(Circle().strokeBorder(Color(hex: 0xD9A653, opacity: 0.6), lineWidth: 1))
                    .padding(4)
            }
            .contentShape(Circle())
    }
}

// MARK: - Zlacený panel

/// Zlacený panel: přechod `#1D1610 → #130E0A`, zlatý okraj 1 pt, vnitřní záře.
/// `double` přidá vnitřní rámeček (karta hodnoty sbírky).
public struct GildedPanelModifier: ViewModifier {
    let cornerRadius: CGFloat
    let double: Bool
    @Environment(\.colorScheme) private var scheme

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = scheme == .dark
        content
            .background {
                shape
                    .fill(LinearGradient(
                        colors: dark ? [Color(hex: 0x241A11), Color(hex: 0x110C08)] : [Color(hex: 0xFFFBF1), Color(hex: 0xF6ECD6)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .overlay {
                        // Teplá záře v pravém horním rohu.
                        shape.fill(RadialGradient(
                            colors: [Color(hex: 0xD9A653, opacity: dark ? 0.16 : 0.12), .clear],
                            center: .topTrailing, startRadius: 0, endRadius: 260
                        ))
                    }
            }
            .overlay {
                shape.strokeBorder(Color(hex: 0xD9A653, opacity: double ? 0.45 : 0.32), lineWidth: 1)
                if double {
                    RoundedRectangle(cornerRadius: max(0, cornerRadius - 5), style: .continuous)
                        .strokeBorder(Color(hex: 0xD9A653, opacity: 0.2), lineWidth: 1)
                        .padding(5)
                }
            }
    }
}

public extension View {
    func gildedPanel(cornerRadius: CGFloat = 18, double: Bool = false) -> some View {
        modifier(GildedPanelModifier(cornerRadius: cornerRadius, double: double))
    }
}

/// Zlacený panel jako kontejner s vnitřním odsazením.
public struct GildedPanel<Content: View>: View {
    private let double: Bool
    private let padding: CGFloat
    private let content: Content

    public init(double: Bool = false, padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.double = double
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .gildedPanel(cornerRadius: double ? 22 : 18, double: double)
    }
}

// MARK: - Ornament

/// Malý nadpis sekce verzálkami s tenkou zlatou linkou, která mizí do stran.
public struct Ornament: View {
    private let text: Text

    public init(_ title: LocalizedStringKey) {
        text = Text(title)
    }

    public init(verbatim title: String) {
        text = Text(verbatim: title)
    }

    public var body: some View {
        HStack(spacing: 8) {
            line(leading: true)
            text
                .font(.caption.weight(.bold))
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(Color.kartickyAccent)
                .multilineTextAlignment(.center)
                .layoutPriority(1)
            line(leading: false)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func line(leading: Bool) -> some View {
        LinearGradient(
            colors: [Color(hex: 0xD9A653, opacity: 0), Color(hex: 0xD9A653, opacity: 0.6)],
            startPoint: leading ? .leading : .trailing, endPoint: leading ? .trailing : .leading
        )
        .frame(minWidth: 12, maxHeight: 1)
        .frame(height: 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Tlačítka a kapsle

/// Hlavní tlačítko: zlatý přechod `#EBC57E → #B9873C`, tmavý text `#241708`, jemný horní lesk.
public struct GoldButtonStyle: ButtonStyle {
    private let cornerRadius: CGFloat
    private let horizontalPadding: CGFloat

    public init(cornerRadius: CGFloat = 14, horizontalPadding: CGFloat = 18) {
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .foregroundStyle(Color(hex: 0x241708))
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: 44)
            .background { GoldFill(cornerRadius: cornerRadius) }
            .shadow(color: Color(hex: 0xD9A653, opacity: 0.3), radius: 7, y: 4)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

public extension ButtonStyle where Self == GoldButtonStyle {
    static var gold: GoldButtonStyle { GoldButtonStyle() }
}

/// Zlatý přechod s leskem (tlačítka, vybraná kapsle).
struct GoldFill: View {
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [Color(hex: 0xEBC57E), Color(hex: 0xB9873C)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                shape.strokeBorder(
                    LinearGradient(colors: [Color(hex: 0xFFF0C8, opacity: 0.6), .clear], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            }
    }
}

/// Kapsle seznamu nebo filtru. Vybraná je zlatá, ostatní tmavé se zlatým okrajem.
public struct KartickyChip<Leading: View, Badge: View>: View {
    private let title: Text
    private let selected: Bool
    private let leading: Leading
    private let badge: Badge

    public init(_ title: Text, selected: Bool = false, @ViewBuilder leading: () -> Leading, @ViewBuilder badge: () -> Badge) {
        self.title = title
        self.selected = selected
        self.leading = leading()
        self.badge = badge()
    }

    public var body: some View {
        HStack(spacing: 6) {
            leading
            title.lineLimit(1)
            badge
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(selected ? Color(hex: 0x241708) : Color.primary)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background {
            if selected {
                GoldFill(cornerRadius: 22)
            } else {
                Capsule()
                    .fill(Color.kartickyChip)
                    .overlay(Capsule().strokeBorder(Color(hex: 0xD9A653, opacity: 0.3), lineWidth: 1))
            }
        }
        .contentShape(Capsule())
    }
}

public extension KartickyChip where Leading == EmptyView, Badge == EmptyView {
    init(_ title: Text, selected: Bool = false) {
        self.init(title, selected: selected) { EmptyView() } badge: { EmptyView() }
    }
}

public extension KartickyChip where Badge == EmptyView {
    init(_ title: Text, selected: Bool = false, @ViewBuilder leading: () -> Leading) {
        self.init(title, selected: selected, leading: leading) { EmptyView() }
    }
}

public extension KartickyChip where Leading == EmptyView {
    init(_ title: Text, selected: Bool = false, @ViewBuilder badge: () -> Badge) {
        self.init(title, selected: selected) { EmptyView() } badge: { badge() }
    }
}

/// Malý zelený odznak („3 zlevnily“).
public struct PositiveBadge: View {
    private let text: Text

    public init(_ text: Text) {
        self.text = text
    }

    public var body: some View {
        text
            .font(.caption.weight(.bold))
            .foregroundStyle(Color(hex: 0x0F2416))
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color(hex: 0x6FCF8E)))
    }
}

// MARK: - Štítek jazyka

/// Štítek jazyka karty („DE“, „JA“, „IT“) na tmavém podkladu se zlatým okrajem.
public struct LanguageBadge: View {
    private let code: String

    /// `lang` ze Scryfallu („de“, „ja“, „zhs“ …).
    public init(_ lang: String) {
        code = String(lang.prefix(2)).uppercased()
    }

    public var body: some View {
        Text(verbatim: code)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(Color(hex: 0xF0CF8A))
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(hex: 0x120D09))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color(hex: 0xD9A653, opacity: 0.5), lineWidth: 1)
                    )
            )
            .accessibilityLabel(Locale.current.localizedString(forLanguageCode: code.lowercased()) ?? code)
    }
}

// MARK: - Rámeček skeneru

/// Zlaté rohy rámečku, do kterého se přikládá karta.
public struct ScanFrame: View {
    public init() {}

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let arm = min(size.width, size.height) * 0.14
            Path { path in
                // levý horní, pravý horní, pravý dolní, levý dolní roh
                path.move(to: CGPoint(x: 0, y: arm))
                path.addLine(to: .zero)
                path.addLine(to: CGPoint(x: arm, y: 0))
                path.move(to: CGPoint(x: size.width - arm, y: 0))
                path.addLine(to: CGPoint(x: size.width, y: 0))
                path.addLine(to: CGPoint(x: size.width, y: arm))
                path.move(to: CGPoint(x: size.width, y: size.height - arm))
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.addLine(to: CGPoint(x: size.width - arm, y: size.height))
                path.move(to: CGPoint(x: arm, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height - arm))
            }
            .stroke(Color(hex: 0xD9A653), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Fantasy") {
    ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            ScreenHeader("Sbírka", lore: "Tvoje pokladnice karet") { Crest() }
            GildedPanel(double: true) {
                VStack(alignment: .leading, spacing: 10) {
                    Ornament("Hodnota pokladu · 12 karet")
                    Text("1 234,50 €").font(.cinzel(32)).foregroundStyle(Color.kartickyHeading)
                }
            }
            HStack {
                KartickyChip(Text("Vše 12"), selected: true)
                KartickyChip(Text("Chci 3"), badge: { PositiveBadge(Text("1 zlevnila")) })
            }
            HStack { LanguageBadge("de"); LanguageBadge("ja") }
            Button("Uložit balíček") {}.buttonStyle(.gold)
            ScanFrame().frame(width: 160)
        }
        .padding()
    }
    .kartickyScreenBackground()
    .preferredColorScheme(.dark)
}
#endif
