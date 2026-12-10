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
/// Levá půlka ubírá, pravá přidává; podržení mění po 10. Štítky ukazují jed, commander damage
/// od každého velitele zvlášť, daň a další žetony; ťuknutí na jméno otevře žetony přímo v panelu,
/// natočené k hráči. V Commanderu přejetí prstem nahoru a dolů přes životy listuje stránkami
/// commander damage od jednotlivých velitelů: ťuknutí tam zapíše zranění a zároveň ubere životy.
struct PlayerPanel: View {
    @Environment(GameModel.self) private var model
    let player: LifePlayer
    let status: PanelStatus
    let trayOpen: Bool
    let changeLife: (Int) -> Void
    let toggleTray: () -> Void
    var endTurn: () -> Void = {}
    /// 0 = životy, 1… = commander damage od `damageSources[page - 1]`.
    @State var page = 0
    /// Směr posledního přejetí (−1 nahoru, 1 dolů), podle něj stránka vyjede.
    @State private var swipeDirection = -1

    private var damageSources: [CommanderDamageSource] {
        model.game.commander ? model.game.commanderDamageSources(for: player.id) : []
    }

    /// Stránka commander damage, když je zvolená a velitel pořád ve hře.
    private var currentSource: CommanderDamageSource? {
        let sources = damageSources
        return page > 0 && page <= sources.count ? sources[page - 1] : nil
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let source = trayOpen ? nil : currentSource
            ZStack {
                if let source, let dealer = model.game.player(source.playerId) {
                    PanelBackground(color: dealer.color, art: dealer.commanderArtURL, dimmed: false)
                        .transition(.opacity)
                } else {
                    PanelBackground(color: player.color, art: player.commanderArtURL, dimmed: status.defeat != nil)
                        .transition(.opacity)
                }
                if trayOpen {
                    PlayerTray(player: player, showsTax: status.showsTax, close: toggleTray)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    let change: (Int) -> Void = { delta in
                        if let source {
                            model.changeCommanderDamage(player.id, from: source.key, by: delta)
                        } else {
                            changeLife(delta)
                        }
                    }
                    let swipe: ((Int) -> Void)? = damageSources.isEmpty ? nil : { flip($0) }
                    HStack(spacing: 0) {
                        LifeTapZone(step: -1, symbol: "−", alignment: .leading, change: change, swipe: swipe)
                        LifeTapZone(step: 1, symbol: "+", alignment: .trailing, change: change, swipe: swipe)
                    }
                    Group {
                        if let source {
                            CommanderDamagePage(player: player, source: source, page: page, pages: damageSources.count + 1, side: side)
                        } else {
                            content(side: side)
                        }
                    }
                    .id(page)
                    .transition(.asymmetric(
                        insertion: .move(edge: swipeDirection < 0 ? .bottom : .top).combined(with: .opacity),
                        removal: .move(edge: swipeDirection < 0 ? .top : .bottom).combined(with: .opacity)
                    ))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay { PanelFrame(status: status) }
        }
        .onChange(of: damageSources.count) { _, count in
            if page > count { page = 0 }
        }
        .onChange(of: trayOpen) { _, open in
            if open { page = 0 }
        }
        .accessibilityElement(children: trayOpen ? .contain : .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAdjustableAction { direction in
            changeLife(direction == .increment ? 1 : -1)
        }
        .accessibilityAction(named: "Ubrat 5 životů") { changeLife(-5) }
        .accessibilityAction(named: "Žetony a commander damage") { toggleTray() }
    }

    /// Přejetí nahoru = další velitel, dolů = předchozí; za posledním zase životy.
    private func flip(_ direction: Int) {
        let pages = damageSources.count + 1
        swipeDirection = direction
        withAnimation(.snappy(duration: 0.28)) {
            page = ((page - direction) % pages + pages) % pages
        }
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
