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
/// natočené k hráči. Přejetí prstem nahoru a dolů přes životy listuje stránkami: commander damage
/// od jednotlivých velitelů (ťuknutí zapíše zranění a zároveň ubere životy), jed, energie,
/// zkušenosti, radiace, storm a daň za velitele.
struct PlayerPanel: View {
    @Environment(GameModel.self) private var model
    let player: LifePlayer
    let status: PanelStatus
    let trayOpen: Bool
    /// Odsazení otevřených žetonů od kapsle uprostřed stolu.
    var trayTopInset: CGFloat = 0
    /// Odsazení jména a životů, když horní hranu panelu zakrývá drahokam uprostřed stolu.
    var contentTopInset: CGFloat = 0
    let changeLife: (Int) -> Void
    let toggleTray: () -> Void
    var endTurn: () -> Void = {}
    /// Zvolená stránka panelu (životy, commander damage od jednoho velitele, nebo žeton).
    @State var page: PanelPage = .life
    /// Směr posledního přejetí (−1 nahoru, 1 dolů), podle něj stránka vyjede.
    @State private var swipeDirection = -1

    /// Stránky, kterými listuje přejetí prstem: životy, commander damage od každého velitele
    /// (jen v Commanderu), jed, energie, zkušenosti, radiace, storm a daň za velitele (když se ukazuje).
    private var pages: [PanelPage] {
        let game = model.game
        var pages: [PanelPage] = [.life]
        if game.commander { pages += game.commanderDamageSources(for: player.id).map(PanelPage.commander) }
        pages += [.counter(.poison), .counter(.energy), .counter(.experience), .counter(.rad), .counter(.storm)]
        if status.showsTax {
            pages.append(.counter(.commanderCasts))
            if player.partner { pages.append(.counter(.partnerCasts)) }
        }
        return pages
    }

    /// Zvolená stránka, když pořád existuje (velitel může odejít, partner se vypnout); jinak životy.
    private var currentPage: PanelPage {
        trayOpen || !pages.contains(page) ? .life : page
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let current = currentPage
            let all = pages
            ZStack {
                switch current {
                case .commander(let source):
                    let dealer = model.game.player(source.playerId)
                    PanelBackground(color: dealer?.color ?? player.color, art: dealer?.commanderArtURL, dimmed: false)
                        .transition(.opacity)
                case .counter(let kind):
                    PanelBackground(color: player.color, art: player.commanderArtURL, dimmed: false)
                        .overlay { Rectangle().fill(kind.tint).opacity(0.55).blendMode(.multiply) }
                        .transition(.opacity)
                case .life:
                    PanelBackground(color: player.color, art: player.commanderArtURL, dimmed: status.defeat != nil)
                        .transition(.opacity)
                }
                if trayOpen {
                    PlayerTray(player: player, showsTax: status.showsTax, topInset: trayTopInset, close: toggleTray)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    let change: (Int) -> Void = { delta in
                        switch current {
                        case .life: changeLife(delta)
                        case .commander(let source): model.changeCommanderDamage(player.id, from: source.key, by: delta)
                        case .counter(let kind): model.changeCounter(player.id, kind, by: delta)
                        }
                    }
                    HStack(spacing: 0) {
                        LifeTapZone(step: -1, symbol: "−", alignment: .leading, change: change, swipe: { flip($0) })
                        LifeTapZone(step: 1, symbol: "+", alignment: .trailing, change: change, swipe: { flip($0) })
                    }
                    Group {
                        switch current {
                        case .life: content(side: side)
                        case .commander(let source):
                            CommanderDamagePage(player: player, source: source, pages: all, current: current, side: side)
                        case .counter(let kind):
                            CounterPage(player: player, kind: kind, pages: all, current: current, side: side)
                        }
                    }
                    .id(current)
                    .transition(.asymmetric(
                        insertion: .move(edge: swipeDirection < 0 ? .bottom : .top).combined(with: .opacity),
                        removal: .move(edge: swipeDirection < 0 ? .top : .bottom).combined(with: .opacity)
                    ))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay { PanelFrame(status: status) }
        }
        .onChange(of: trayOpen) { _, open in
            if open { page = .life }
        }
        // Nová hra nebo „Znovu od začátku“: každý panel zase ukáže životy. Jinak zůstal na stránce,
        // kam ho kdo naposledy přejel (commander damage, jed …), a ukazoval tam 0 místo životů.
        .onChange(of: model.game.startedAt) { page = .life }
        .accessibilityElement(children: trayOpen ? .contain : .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAdjustableAction { direction in
            changeLife(direction == .increment ? 1 : -1)
        }
        .accessibilityAction(named: "Ubrat 5 životů") { changeLife(-5) }
        .accessibilityAction(named: "Žetony a commander damage") { toggleTray() }
    }

    /// Přejetí nahoru = další stránka, dolů = předchozí; za poslední zase životy.
    private func flip(_ direction: Int) {
        let all = pages
        let index = all.firstIndex(of: currentPage) ?? 0
        swipeDirection = direction
        withAnimation(.snappy(duration: 0.28)) {
            page = all[((index - direction) % all.count + all.count) % all.count]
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
        .padding(.top, contentTopInset)
    }
}
