import KartickyCore
import KartickyUI
import SwiftUI

/// Co panel hráče ukazuje kromě životů.
struct PanelStatus: Equatable {
    var defeat: String?
    var isWinner = false
    var isSpotlit = false
    var startsGame = false
    var isMonarch = false
    var hasInitiative = false
    var showsTax = false
    /// Hráč je na tahu: od kdy a kolikátý tah hry.
    var turnStartedAt: Date?
    var turn: Int?
    var isActive: Bool { turn != nil }
}

/// Panel hráče: přechod barvy many, zlatý vnitřní rámeček, viněta, jméno a životy v Cinzelu.
/// Levá půlka ubírá, pravá přidává; podržení mění po 10. Štítky ukazují jed, commander damage,
/// daň a další žetony; ťuknutí na jméno otevře žetony přímo v panelu, natočené k hráči.
struct PlayerPanel: View {
    let player: LifePlayer
    let status: PanelStatus
    let trayOpen: Bool
    let changeLife: (Int) -> Void
    let toggleTray: () -> Void
    var endTurn: () -> Void = {}

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                PanelBackground(color: player.color, art: player.commanderArtURL, dimmed: status.defeat != nil)
                if trayOpen {
                    PlayerTray(player: player, showsTax: status.showsTax, close: toggleTray)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    HStack(spacing: 0) {
                        LifeTapZone(step: -1, symbol: "−", alignment: .leading, change: changeLife)
                        LifeTapZone(step: 1, symbol: "+", alignment: .trailing, change: changeLife)
                    }
                    content(side: side)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay { PanelFrame(status: status) }
        }
        .accessibilityElement(children: trayOpen ? .contain : .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAdjustableAction { direction in
            changeLife(direction == .increment ? 1 : -1)
        }
        .accessibilityAction(named: "Ubrat 5 životů") { changeLife(-5) }
        .accessibilityAction(named: "Žetony a commander damage") { toggleTray() }
    }

    private var accessibilityText: String {
        var parts = ["\(player.name): \(player.life) \(lifeWord(player.life))"]
        if player.counter(.poison) > 0 { parts.append("jed \(player.counter(.poison))") }
        if player.maxCommanderDamage > 0 { parts.append("commander damage \(player.maxCommanderDamage)") }
        if let defeat = status.defeat { parts.append("vypadl: \(defeat)") }
        if status.isWinner { parts.append("vítěz") }
        return parts.joined(separator: ", ")
    }

    private func content(side: CGFloat) -> some View {
        VStack(spacing: side * 0.02) {
            PanelBadges(status: status)
            Button(action: toggleTray) {
                HStack(spacing: 4) {
                    Text(verbatim: player.name)
                        .font(.cinzelFixed(max(12, side * 0.075)))
                        .tracking(1)
                        .lineLimit(1)
                    Image(systemName: "chevron.down.circle.fill")
                        .font(.system(size: max(11, side * 0.06)))
                        .opacity(0.7)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            LifeNumber(player: player, side: side)
            if let defeat = status.defeat {
                Label(defeat, systemImage: "skull")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.black.opacity(0.45)))
                    .allowsHitTesting(false)
            } else {
                CounterChips(player: player, showsTax: status.showsTax)
                    .allowsHitTesting(false)
            }
            if status.isActive && status.defeat == nil {
                EndTurnButton(status: status, action: endTurn)
                    // Tlačítko má vlastní pozadí, smí sahat blíž k okraji než text panelu.
                    .padding(.horizontal, -side * 0.1)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, side * 0.14)
        .padding(.vertical, 8)
    }
}
