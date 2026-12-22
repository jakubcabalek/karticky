import CoreText
import SwiftUI
import UIKit

// Barvy a písmo Swift aplikace: „inkoust a jiskra“. Chladné téměř černé pozadí, plochy
// odlišené jasem (ne rámečkem), jeden živý akcent (jiskra) a barvy many jako jediná další barva.
// Popis vzhledu: docs/swiftui-design.md. Výchozí je tmavý režim, světlý má stejné role barev.

public extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// Barva podle vzhledu (světlý / tmavý režim).
    init(light: UInt32, dark: UInt32, lightOpacity: Double = 1, darkOpacity: Double = 1) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(Color(hex: dark, opacity: darkOpacity))
                : UIColor(Color(hex: light, opacity: lightOpacity))
        })
    }

    // MARK: Plochy

    /// Pozadí obrazovky (inkoust).
    static let kartickyBackground = Color(light: 0xF4F3F0, dark: 0x0B0C10)
    /// Plocha panelu, řádku seznamu a kapsle.
    static let kartickySurface = Color(light: 0xFFFFFF, dark: 0x15171D)
    /// Plocha o stupeň výš: vedlejší tlačítko, pole, vybraný segment, ikona v řádku.
    static let kartickySurfaceRaised = Color(light: 0xE9E8E4, dark: 0x1F222B)
    /// Vlasová linka: horní hrana ploch a oddělovače řádků.
    static let kartickyHairline = Color(light: 0x000000, dark: 0xFFFFFF, lightOpacity: 0.08, darkOpacity: 0.07)

    // MARK: Text

    /// Hlavní text a nadpisy.
    static let kartickyHeading = Color(light: 0x14161B, dark: 0xF4F5F7)
    /// Vedlejší text (podtitulky, popisy řádků).
    static let kartickyLore = Color(light: 0x555B68, dark: 0x9BA1AE)
    /// Nejtišší text (meta řádky karet, nadpisy sekcí).
    static let kartickyMuted = Color(light: 0x666C7A, dark: 0x858C9A)
    /// Ceny: hlavní barva textu, odlišuje je řez a číslice stejné šířky.
    static let kartickyPrice = Color(light: 0x14161B, dark: 0xF4F5F7)

    // MARK: Akcent a stavy

    /// Jiskra: tint, odkazy, hlavní tlačítko, Skenovat. Jediná akcentová barva aplikace.
    static let kartickyAccent = Color(light: 0xC8480F, dark: 0xFF7A33)
    /// Světlejší konec přechodu hlavního tlačítka.
    static let kartickyAccentBright = Color(hex: 0xFFB23E)
    /// Sytý konec přechodu hlavního tlačítka (v obou režimech stejný, text na něm je tmavý).
    static let kartickyAccentFill = Color(hex: 0xFF7A33)
    /// Text a ikony na akcentové výplni.
    static let kartickyOnAccent = Color(hex: 0x1C0E05)
    /// „Máš“, „přidáno“, „zlevnilo“.
    static let kartickyPositive = Color(light: 0x14803F, dark: 0x4ED68A)
    /// „Chybí“, „zkontroluj“.
    static let kartickyWarning = Color(light: 0x8A5A00, dark: 0xFFC94A)
    /// Poplach ve Hře (smrtelné zranění, jed na hraně) a pád ceny pod nulu.
    static let kartickyDanger = Color(light: 0xB3261E, dark: 0xFF8A70)

    // MARK: Starší jména (stejné role, nový vzhled)

    /// Pozadí kapslí a malých tlačítek. Nově `kartickySurface`.
    static let kartickyChip = kartickySurface
    /// Okraj panelů a kapslí. Nově `kartickyHairline`.
    static let kartickyGoldLine = kartickyHairline
}

/// Barva many podle písmena ze Scryfallu (W, U, B, R, G, C).
public enum ManaColor: String, CaseIterable, Sendable {
    case white = "W", blue = "U", black = "B", red = "R", green = "G", colorless = "C"

    public var color: Color {
        switch self {
        case .white: Color(hex: 0xF2E9C9)
        case .blue: Color(hex: 0x4A9DF0)
        case .black: Color(hex: 0x8A78A0)
        case .red: Color(hex: 0xF0553A)
        case .green: Color(hex: 0x3FB267)
        case .colorless: Color(hex: 0xA9B0BC)
        }
    }

    /// Přechod panelu hráče ve Hře (světlá → tmavá). Syté, bílý text na nich musí zůstat čitelný.
    public var lifeGradient: [Color] {
        switch self {
        case .white: [Color(hex: 0xD9CB9C), Color(hex: 0xA08A55), Color(hex: 0x5E4E2A)]
        case .blue: [Color(hex: 0x4A9DF0), Color(hex: 0x2567B8), Color(hex: 0x143E78)]
        case .black: [Color(hex: 0x7B6A92), Color(hex: 0x473A58), Color(hex: 0x2A2236)]
        case .red: [Color(hex: 0xF0553A), Color(hex: 0xBE3A22), Color(hex: 0x8E2414)]
        case .green: [Color(hex: 0x3FB267), Color(hex: 0x24803F), Color(hex: 0x12512C)]
        case .colorless: [Color(hex: 0x9AA2AF), Color(hex: 0x646B78), Color(hex: 0x3A3F4A)]
        }
    }

    /// Barvy many v pořadí WUBRG, neznámé a duplicitní vynechané.
    public static func from(_ letters: [String]) -> [ManaColor] {
        let set = Set(letters)
        return [.white, .blue, .black, .red, .green].filter { set.contains($0.rawValue) }
    }
}

// MARK: - Písmo

/// Přibalené písmo Bricolage Grotesque (licence OFL, `Resources/Fonts`; pevné řezy z variabilního
/// písma: wght 800 a 600 při wdth 88, zúžený wght 800 při wdth 75). Registruje se samo při prvním
/// použití, takže funguje v aplikaci, v náhledech i v testech bez `UIAppFonts`.
public enum KartickyFont {
    public static let displayBold = "BricolageGrotesque-ExtraBold"
    public static let displaySemiBold = "BricolageGrotesque-SemiBold"
    /// Zúžený řez pro velká čísla (životy ve Hře).
    public static let displayCondensed = "BricolageGrotesque-CondensedExtraBold"

    /// `true`, když jsou všechna písma k dispozici (test to hlídá).
    public static let isRegistered: Bool = {
        let bundle = Bundle(for: BundleToken.self)
        return [displayBold, displaySemiBold, displayCondensed].allSatisfy { name in
            if UIFont(name: name, size: 12) != nil { return true }
            guard let url = bundle.url(forResource: name, withExtension: "ttf") else { return false }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            return UIFont(name: name, size: 12) != nil
        }
    }()
}

private final class BundleToken {}

public extension Font {
    /// Titulkové písmo: titulky obrazovek, velká čísla, jména balíčků. Roste s Dynamic Type podle `style`.
    static func display(_ size: CGFloat, bold: Bool = true, relativeTo style: Font.TextStyle = .title) -> Font {
        _ = KartickyFont.isRegistered
        return .custom(bold ? KartickyFont.displayBold : KartickyFont.displaySemiBold, size: size, relativeTo: style)
    }

    /// Titulkové písmo v pevné velikosti: čísla, která se řídí velikostí panelu, ne Dynamic Type.
    /// `condensed` je zúžený řez pro životy ve Hře (trojciferné číslo se vejde do panelu).
    static func displayFixed(_ size: CGFloat, bold: Bool = true, condensed: Bool = false) -> Font {
        _ = KartickyFont.isRegistered
        let name = condensed ? KartickyFont.displayCondensed : (bold ? KartickyFont.displayBold : KartickyFont.displaySemiBold)
        return .custom(name, fixedSize: size)
    }

    // Starší jména (písma Cinzel a Cormorant už v aplikaci nejsou): vedou na nové písmo
    // a systémový podtitulek, dokud je obrazovky nepřestanou používat.

    static func cinzel(_ size: CGFloat, bold: Bool = true, relativeTo style: Font.TextStyle = .title) -> Font {
        display(size, bold: bold, relativeTo: style)
    }

    static func cinzelFixed(_ size: CGFloat, bold: Bool = true) -> Font {
        displayFixed(size, bold: bold)
    }

    static func lore(_ size: CGFloat = 17, relativeTo style: Font.TextStyle = .body) -> Font {
        size >= 20 ? .system(.title3) : (size >= 16 ? .system(.subheadline) : .system(.footnote))
    }
}
