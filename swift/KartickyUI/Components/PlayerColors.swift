import KartickyCore
import SwiftUI

/// Barvy panelů hráčů ve Hře: přechody barev many (`ManaColor.lifeGradient`) a jantarová (šestá barva pro šestého hráče).
public extension PlayerColor {
    var lifeGradient: [Color] {
        switch self {
        case .white: ManaColor.white.lifeGradient
        case .blue: ManaColor.blue.lifeGradient
        case .black: ManaColor.black.lifeGradient
        case .red: ManaColor.red.lifeGradient
        case .green: ManaColor.green.lifeGradient
        case .gold: [Color(hex: 0xF2A93B), Color(hex: 0xB9741C), Color(hex: 0x6B3F0C)]
        }
    }

    /// Plná barva pro tečky (výběr barvy, zdroj commander damage).
    var swatch: Color {
        switch self {
        case .white: ManaColor.white.color
        case .blue: ManaColor.blue.color
        case .black: ManaColor.black.color
        case .red: ManaColor.red.color
        case .green: ManaColor.green.color
        case .gold: Color(hex: 0xF2A93B)
        }
    }

    var label: String {
        switch self {
        case .white: "Bílá"
        case .blue: "Modrá"
        case .black: "Černá"
        case .red: "Červená"
        case .green: "Zelená"
        case .gold: "Zlatá"
        }
    }
}
