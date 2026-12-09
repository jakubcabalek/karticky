import CoreText
import SwiftUI
import UIKit

// Barvy a písmo Swift aplikace: „noční stůl při svíčce“, staré zlato, barvy many.
// Popis vzhledu: docs/swiftui-design.md, přesné hodnoty: docs/redesign/*.dc.html.
// Výchozí návrh je tmavý; světlý režim je pergamenový se ztmaveným zlatem, ať je čitelný.

public extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// Barva podle vzhledu: `dark` je hodnota z návrhu, `light` její čitelná obdoba na pergamenu.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }

    /// Staré zlato: tint, odkazy, aktivní záložka, rámečky.
    static let kartickyAccent = Color(light: 0x7E5A1C, dark: 0xD9A653)
    /// Světlé zlato: ceny.
    static let kartickyPrice = Color(light: 0x6E4C14, dark: 0xF0CF8A)
    /// Pergamenová: nadpisy.
    static let kartickyHeading = Color(light: 0x2E2014, dark: 0xF3E6C8)
    /// Lore podtitulky a popisky.
    static let kartickyLore = Color(light: 0x6E5838, dark: 0xBFA67A)
    /// Vedlejší text (meta řádky karet).
    static let kartickyMuted = Color(light: 0x6B5F50, dark: 0xA89E92)
    /// „Máš“, „přidáno“, „zlevnilo“.
    static let kartickyPositive = Color(light: 0x1F7A3D, dark: 0x6FCF8E)
    /// „Chybí“, „zkontroluj“.
    static let kartickyWarning = Color(light: 0x8A5A00, dark: 0xF2C14E)
    /// Pozadí kapslí a malých tlačítek.
    static let kartickyChip = Color(light: 0xFBF4E3, dark: 0x1C1610)
    /// Okraj zlacených panelů a kapslí.
    static let kartickyGoldLine = Color(hex: 0xD9A653, opacity: 0.32)
}

/// Barva many podle písmena ze Scryfallu (W, U, B, R, G, C).
public enum ManaColor: String, CaseIterable, Sendable {
    case white = "W", blue = "U", black = "B", red = "R", green = "G", colorless = "C"

    public var color: Color {
        switch self {
        case .white: Color(hex: 0xF4EBCF)
        case .blue: Color(hex: 0x5C9BD1)
        case .black: Color(hex: 0x4A3F4F)
        case .red: Color(hex: 0xE0663A)
        case .green: Color(hex: 0x5E9B4C)
        case .colorless: Color(hex: 0xB8AE9C)
        }
    }

    /// Přechod panelu hráče ve Hře (světlá → tmavá).
    public var lifeGradient: [Color] {
        switch self {
        case .white: [Color(hex: 0xF6EDD2), Color(hex: 0xB59E6E), Color(hex: 0x5C4B2C)]
        case .blue: [Color(hex: 0x6FAEDD), Color(hex: 0x2D5778), Color(hex: 0x16324A)]
        case .black: [Color(hex: 0x7D6E8A), Color(hex: 0x3A3142), Color(hex: 0x1A151E)]
        case .red: [Color(hex: 0xF49A5C), Color(hex: 0xB2431F), Color(hex: 0x5A1C0C)]
        case .green: [Color(hex: 0x9CC870), Color(hex: 0x3F6328), Color(hex: 0x1F3514)]
        case .colorless: [Color(hex: 0xE2DACB), Color(hex: 0x857A6A), Color(hex: 0x3A342C)]
        }
    }

    /// Barvy many v pořadí WUBRG, neznámé a duplicitní vynechané.
    public static func from(_ letters: [String]) -> [ManaColor] {
        let set = Set(letters)
        return [.white, .blue, .black, .red, .green].filter { set.contains($0.rawValue) }
    }
}

// MARK: - Písmo

/// Přibalená písma (licence OFL, `Resources/Fonts`). Registrují se sama při prvním použití,
/// takže fungují v aplikaci, v náhledech i v testech bez `UIAppFonts`.
public enum KartickyFont {
    public static let cinzelBold = "Cinzel-Bold"
    public static let cinzelSemiBold = "Cinzel-SemiBold"
    public static let loreMedium = "CormorantGaramond-MediumItalic"
    public static let loreSemiBold = "CormorantGaramond-SemiBoldItalic"

    /// `true`, když jsou všechna písma k dispozici (test to hlídá).
    public static let isRegistered: Bool = {
        let bundle = Bundle(for: BundleToken.self)
        return [cinzelBold, cinzelSemiBold, loreMedium, loreSemiBold].allSatisfy { name in
            if UIFont(name: name, size: 12) != nil { return true }
            guard let url = bundle.url(forResource: name, withExtension: "ttf") else { return false }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            return UIFont(name: name, size: 12) != nil
        }
    }()
}

private final class BundleToken {}

public extension Font {
    /// Cinzel: titulky obrazovek, velká čísla, jména balíčků. Roste s Dynamic Type podle `style`.
    static func cinzel(_ size: CGFloat, bold: Bool = true, relativeTo style: Font.TextStyle = .title) -> Font {
        _ = KartickyFont.isRegistered
        return .custom(bold ? KartickyFont.cinzelBold : KartickyFont.cinzelSemiBold, size: size, relativeTo: style)
    }

    /// Cinzel v pevné velikosti: životy ve Hře, které se řídí velikostí panelu, ne Dynamic Type.
    static func cinzelFixed(_ size: CGFloat, bold: Bool = true) -> Font {
        _ = KartickyFont.isRegistered
        return .custom(bold ? KartickyFont.cinzelBold : KartickyFont.cinzelSemiBold, fixedSize: size)
    }

    /// Cormorant Garamond kurzíva: jeden „lore“ podtitulek pod titulkem obrazovky.
    static func lore(_ size: CGFloat = 17, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = KartickyFont.isRegistered
        return .custom(KartickyFont.loreMedium, size: size, relativeTo: style)
    }
}
