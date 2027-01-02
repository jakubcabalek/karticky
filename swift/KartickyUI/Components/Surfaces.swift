import SwiftUI

// Povrch aplikace nad systémovým ovládáním (docs/swiftui-design.md): pozadí s aurou, titulek
// v titulkovém písmu, panely odlišené jasem, nadpis sekce, hlavní a vedlejší tlačítko, kapsle.

// MARK: - Pozadí

/// Pozadí obrazovky: inkoust s jemnou aurou nahoře (jiskra vpravo, modrá vlevo). Aura je to jediné,
/// co na pozadí svítí; ve světlém režimu je sotva znát.
public struct KartickyBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        let dark = scheme == .dark
        Rectangle()
            .fill(Color.kartickyBackground)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    ZStack {
                        aura(Color(hex: 0xFF7A33, opacity: dark ? 0.20 : 0.10), radius: width * 0.75)
                            .position(x: width * 0.9, y: -width * 0.1)
                        aura(Color(hex: 0x4A9DF0, opacity: dark ? 0.10 : 0.07), radius: width * 0.6)
                            .position(x: 0, y: 0)
                    }
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    private func aura(_ color: Color, radius: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
    }
}

public extension View {
    /// Pozadí obrazovky s aurou; seznamy ztratí své systémové šedé pozadí. Na iPadu drží obsah
    /// uprostřed v čitelné šířce (`ScreenWidth`), pozadí jde až do krajů.
    func kartickyScreenBackground(width: ScreenWidth = .readable) -> some View {
        scrollContentBackground(.hidden)
            .modifier(ScreenWidthModifier(width: width))
            .background { KartickyBackground() }
    }
}

// MARK: - Titulek

/// Titulek obrazovky v titulkovém písmu, pod ním nejvýš jeden podtitulek (parametr `lore`),
/// vpravo volitelný prvek (profil, tlačítko). Hlavní záložky mají 36 pt, podobrazovky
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
            VStack(alignment: .leading, spacing: 4) {
                title
                    .font(.display(compact ? 28 : 36, relativeTo: compact ? .title : .largeTitle))
                    .tracking(compact ? -0.5 : -0.9)
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                    .minimumScaleFactor(0.6)
                    .lineLimit(compact ? 2 : 1)
                if let lore {
                    lore
                        .font(.subheadline)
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

/// Kulaté tlačítko profilu vpravo nahoře (otevírá Nastavení).
public struct Crest: View {
    private let systemImage: String

    public init(systemImage: String = "person.fill") {
        self.systemImage = systemImage
    }

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.kartickyLore)
            .frame(width: 44, height: 44)
            .background {
                Circle()
                    .fill(Color.kartickySurfaceRaised)
                    .overlay(Circle().strokeBorder(Color.kartickyHairline, lineWidth: 1))
                    .padding(3)
            }
            .contentShape(Circle())
    }
}

// MARK: - Panel

/// Panel: plocha `kartickySurface` s vlasovou linkou na horní hraně a měkkým stínem, bez rámečku.
/// `double` je hlavní panel obrazovky (hodnota sbírky, rozehraná hra): navíc nádech akcentu v rohu.
/// Jména `gildedPanel` a `GildedPanel` zůstala z předchozího vzhledu.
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
                    .fill(Color.kartickySurface)
                    .overlay {
                        if double {
                            shape.fill(LinearGradient(
                                colors: [Color(hex: 0xFF7A33, opacity: dark ? 0.11 : 0.08), Color(hex: 0xFF7A33, opacity: 0)],
                                startPoint: .topTrailing, endPoint: .bottomLeading
                            ))
                        }
                    }
                    .shadow(color: .black.opacity(dark ? 0.35 : 0.06), radius: 14, y: 8)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.kartickyHairline, Color.kartickyHairline.opacity(0.2)], startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
    }
}

public extension View {
    func gildedPanel(cornerRadius: CGFloat = 20, double: Bool = false) -> some View {
        modifier(GildedPanelModifier(cornerRadius: cornerRadius, double: double))
    }

    /// Panel pod novým jménem: `prominent` je hlavní panel obrazovky s nádechem akcentu.
    func kartickyPanel(cornerRadius: CGFloat = 20, prominent: Bool = false) -> some View {
        modifier(GildedPanelModifier(cornerRadius: cornerRadius, double: prominent))
    }
}

/// Panel jako kontejner s vnitřním odsazením.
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
            .gildedPanel(cornerRadius: double ? 24 : 20, double: double)
    }
}

// MARK: - Nadpis sekce

/// Malý nadpis sekce: verzálky, tichá barva, zarovnaný vlevo s obsahem pod ním.
/// Jméno `Ornament` zůstalo z předchozího vzhledu (dřív zlatá linka do stran).
public struct Ornament: View {
    private let text: Text

    public init(_ title: LocalizedStringKey) {
        text = Text(title)
    }

    public init(verbatim title: String) {
        text = Text(verbatim: title)
    }

    public var body: some View {
        text
            .font(.caption.weight(.bold))
            .tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(Color.kartickyMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Ikona řádku v barevném čtverci (rozcestník Hry, Nastavení): barva má 16 % jako podklad.
public struct IconTile: View {
    private let systemImage: String
    private let tint: Color
    private let size: CGFloat

    public init(systemImage: String, tint: Color = .kartickyAccent, size: CGFloat = 38) {
        self.systemImage = systemImage
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.29, style: .continuous).fill(tint.opacity(0.16)))
            .accessibilityHidden(true)
    }
}

// MARK: - Tlačítka a kapsle

/// Hlavní tlačítko: přechod jiskry (`#FFB23E → #FF7A33`), tmavý text, záře pod tlačítkem,
/// při stisku se pružně zmáčkne. Nejvýš jedno na obrazovku. Jméno `.gold` zůstalo z dřívějška.
public struct GoldButtonStyle: ButtonStyle {
    private let cornerRadius: CGFloat
    private let horizontalPadding: CGFloat
    @Environment(\.isEnabled) private var enabled

    public init(cornerRadius: CGFloat = 14, horizontalPadding: CGFloat = 18) {
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .foregroundStyle(Color.kartickyOnAccent)
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: 46)
            .background { GoldFill(cornerRadius: cornerRadius) }
            .shadow(color: Color.kartickyAccentFill.opacity(enabled ? 0.45 : 0), radius: 10, y: 6)
            .saturation(enabled ? 1 : 0.2)
            .opacity(enabled ? 1 : 0.55)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Vedlejší tlačítko: zvýšená plocha, hlavní barva textu. Vedle hlavního tlačítka nebo samostatně.
public struct QuietButtonStyle: ButtonStyle {
    private let cornerRadius: CGFloat
    private let horizontalPadding: CGFloat

    public init(cornerRadius: CGFloat = 14, horizontalPadding: CGFloat = 18) {
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.kartickyHeading)
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: 46)
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.kartickySurfaceRaised))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Stisk dlaždice nebo karty: obsah se pružně zmenší, nic dalšího se nemění.
public struct PressableButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == GoldButtonStyle {
    static var gold: GoldButtonStyle { GoldButtonStyle() }
    /// Hlavní tlačítko pod novým jménem.
    static var kartickyPrimary: GoldButtonStyle { GoldButtonStyle() }
}

public extension ButtonStyle where Self == QuietButtonStyle {
    static var kartickyQuiet: QuietButtonStyle { QuietButtonStyle() }
}

public extension ButtonStyle where Self == PressableButtonStyle {
    static var kartickyPressable: PressableButtonStyle { PressableButtonStyle() }
}

/// Výplň hlavního tlačítka a tlačítka Skenovat: přechod jiskry s leskem na horní hraně.
public struct GoldFill: View {
    let cornerRadius: CGFloat

    public init(cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [.kartickyAccentBright, .kartickyAccentFill], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                shape.strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.45), .clear], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            }
    }
}

/// Kapsle seznamu nebo filtru. Vybraná je obrácená (světlá na tmavém, tmavá na světlém), ostatní plocha.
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
        .foregroundStyle(selected ? Color.kartickyBackground : Color.kartickyHeading)
        .padding(.horizontal, 15)
        .frame(minHeight: 44)
        .background {
            if selected {
                Capsule().fill(Color.kartickyHeading)
            } else {
                Capsule()
                    .fill(Color.kartickySurface)
                    .overlay(Capsule().strokeBorder(Color.kartickyHairline, lineWidth: 1))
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
            .foregroundStyle(Color.kartickyPositive)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.kartickyPositive.opacity(0.16)))
    }
}

// MARK: - Štítek jazyka

/// Štítek jazyka karty („DE“, „JA“, „IT“) na tmavém podkladu (leží i na obrázku karty).
public struct LanguageBadge: View {
    private let code: String

    /// `lang` ze Scryfallu („de“, „ja“, „zhs“ …).
    public init(_ lang: String) {
        code = String(lang.prefix(2)).uppercased()
    }

    public var body: some View {
        Text(verbatim: code)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(hex: 0x0B0C10, opacity: 0.88))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                    )
            )
            .accessibilityLabel(Locale.current.localizedString(forLanguageCode: code.lowercased()) ?? code)
    }
}

// MARK: - Rámeček skeneru

/// Rohy rámečku, do kterého se přikládá karta: bílé, na živém obraze kamery jsou vidět vždy.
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
            .stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            .shadow(color: .black.opacity(0.35), radius: 4)
        }
        .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Povrch") {
    ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            ScreenHeader("Sbírka") { Crest() }
            GildedPanel(double: true) {
                VStack(alignment: .leading, spacing: 10) {
                    Ornament("Hodnota pokladu · 12 karet")
                    Text("1 234,50 €").font(.display(32)).foregroundStyle(Color.kartickyHeading)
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
