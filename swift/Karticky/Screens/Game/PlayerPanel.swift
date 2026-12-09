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

// MARK: - Části panelu

/// Životy v Cinzelu s bublinou rychlých změn („−3“), která po chvíli zmizí.
struct LifeNumber: View {
    @Environment(GameModel.self) private var model
    let player: LifePlayer
    let side: CGFloat

    var body: some View {
        Text(verbatim: "\(player.life)")
            .font(.cinzelFixed(side * 0.4))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(player.life)))
            .animation(.snappy(duration: 0.2), value: player.life)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .overlay(alignment: .topTrailing) {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let delta = model.game.recentDelta(player.id, now: max(context.date, model.currentDate))
                    if delta != 0 {
                        Text(verbatim: delta > 0 ? "+\(delta)" : "−\(-delta)")
                            .font(.system(size: max(13, side * 0.08), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color(hex: delta > 0 ? 0x1F6E3A : 0x7A1F14, opacity: 0.85)))
                            .offset(x: side * 0.12, y: -side * 0.02)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .allowsHitTesting(false)
    }
}

/// Polovina panelu: ťuknutí ±1, podržení ±10 a dál po 10, dokud prst drží.
struct LifeTapZone: View {
    let step: Int
    let symbol: String
    let alignment: Alignment
    let change: (Int) -> Void

    @State private var hold: Task<Void, Never>?
    @State private var repeated = false
    @State private var pressed = false

    var body: some View {
        Rectangle()
            .fill(.white.opacity(pressed ? 0.08 : 0))
            .contentShape(Rectangle())
            .overlay(alignment: alignment) {
                Text(verbatim: symbol)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 16)
                    .allowsHitTesting(false)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in start() }
                    .onEnded { _ in finish() }
            )
            .accessibilityHidden(true)
    }

    private func start() {
        guard hold == nil else { return }
        pressed = true
        repeated = false
        hold = Task {
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                repeated = true
                change(step * 10)
                try? await Task.sleep(for: .milliseconds(650))
            }
        }
    }

    private func finish() {
        hold?.cancel()
        hold = nil
        pressed = false
        if !repeated { change(step) }
    }
}

/// Štítky nad jménem: začíná, monarcha, iniciativa, vítěz.
struct PanelBadges: View {
    let status: PanelStatus

    var body: some View {
        HStack(spacing: 6) {
            if status.isWinner { badge("Vítězství", "trophy.fill", gold: true) }
            if status.startsGame { badge("Začíná", "flag.fill", gold: true) }
            if status.isMonarch { badge("Monarcha", "crown.fill", gold: false) }
            if status.hasInitiative { badge("Iniciativa", "door.left.hand.open", gold: false) }
        }
        .allowsHitTesting(false)
    }

    private func badge(_ title: LocalizedStringKey, _ symbol: String, gold: Bool) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(gold ? Color(hex: 0x241708) : .white)
            .background(Capsule().fill(gold ? AnyShapeStyle(LinearGradient(
                colors: [Color(hex: 0xEBC57E), Color(hex: 0xB9873C)], startPoint: .top, endPoint: .bottom
            )) : AnyShapeStyle(Color.black.opacity(0.3))))
    }
}

/// Štítky žetonů pod životy (jen nenulové): jed, nejvíc commander damage od jednoho velitele, daň …
struct CounterChips: View {
    let player: LifePlayer
    let showsTax: Bool

    var body: some View {
        let chips = items
        if !chips.isEmpty {
            HStack(spacing: 5) {
                ForEach(chips, id: \.symbol) { chip in
                    HStack(spacing: 3) {
                        Image(systemName: chip.symbol).font(.system(size: 10, weight: .bold))
                        Text(verbatim: chip.text).font(.caption2.weight(.bold)).monospacedDigit()
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(chip.alarm ? Color(hex: 0x7A1F14, opacity: 0.8) : .black.opacity(0.28)))
                }
            }
            .lineLimit(1)
        }
    }

    private struct Chip {
        let symbol: String
        let text: String
        var alarm = false
    }

    private var items: [Chip] {
        var chips: [Chip] = []
        let poison = player.counter(.poison)
        if poison > 0 { chips.append(Chip(symbol: "drop.fill", text: "\(poison)/10", alarm: poison >= 7)) }
        let damage = player.maxCommanderDamage
        if damage > 0 { chips.append(Chip(symbol: "shield.lefthalf.filled", text: "\(damage)/21", alarm: damage >= 15)) }
        if showsTax && player.commanderTax() > 0 { chips.append(Chip(symbol: "crown", text: "+\(player.commanderTax())")) }
        if player.counter(.energy) > 0 { chips.append(Chip(symbol: "bolt.fill", text: "\(player.counter(.energy))")) }
        if player.counter(.experience) > 0 { chips.append(Chip(symbol: "star.fill", text: "\(player.counter(.experience))")) }
        if player.counter(.rad) > 0 { chips.append(Chip(symbol: "atom", text: "\(player.counter(.rad))")) }
        if player.counter(.storm) > 0 { chips.append(Chip(symbol: "tornado", text: "\(player.counter(.storm))")) }
        return chips
    }
}

/// Přechod barvy many s vinětou; vyřazený hráč zešedne.
struct PanelBackground: View {
    let color: PlayerColor
    var art: URL?
    let dimmed: Bool

    var body: some View {
        LinearGradient(colors: color.lifeGradient, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                // Ilustrace velitele prosvítá přechodem barvy, ať jsou životy pořád čitelné.
                if let art {
                    AsyncImage(url: art, transaction: Transaction(animation: .easeIn(duration: 0.4))) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill().opacity(0.55).blendMode(.overlay)
                        }
                    }
                    .allowsHitTesting(false)
                    .clipped()
                }
            }
            .overlay {
                GeometryReader { proxy in
                    RadialGradient(
                        colors: [.clear, .black.opacity(0.4)], center: .center,
                        startRadius: min(proxy.size.width, proxy.size.height) * 0.25,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.75
                    )
                }
            }
            .saturation(dimmed ? 0.15 : 1)
            .overlay(Color.black.opacity(dimmed ? 0.45 : 0))
            .animation(.easeInOut(duration: 0.4), value: dimmed)
    }
}

/// Zlatý vnitřní rámeček; při losování a vítězství září.
struct PanelFrame: View {
    let status: PanelStatus

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let glowing = status.isSpotlit || status.isWinner
        let active = status.isActive && status.defeat == nil
        ZStack {
            shape.strokeBorder(
                Color(hex: 0xF0CF8A, opacity: glowing ? 1 : active ? 0.85 : 0.45),
                lineWidth: glowing ? 4 : active ? 2.5 : 1
            )
                .shadow(color: Color(hex: 0xF0CF8A, opacity: glowing ? 0.9 : active ? 0.5 : 0), radius: 12)
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.black.opacity(0.18), lineWidth: 5)
                .padding(1)
        }
        .animation(.easeOut(duration: 0.15), value: glowing)
        .allowsHitTesting(false)
    }
}

/// „Konec tahu“ v panelu hráče na tahu: číslo tahu a jak dlouho tah běží. Monarcha dostane
/// připomínku, že si na začátku závěrečné fáze lízne kartu (pravidlo 724.1).
struct EndTurnButton: View {
    let status: PanelStatus
    /// Čas tahu podle hodin hry (`GameModel.clock`), ne podle TimelineView: náhledy a snapshoty mají pevný čas.
    @Environment(GameModel.self) private var model
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Na úzkých panelech (5–6 hráčů, velké písmo) se popisek zkracuje, aby se nikdy neořízl.
            // TimelineView jen překresluje každou sekundu; čas bere z hodin hry.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                ViewThatFits(in: .horizontal) {
                    ForEach(Detail.allCases, id: \.self) { detail in
                        HStack(spacing: 6) {
                            Image(systemName: "hourglass")
                            Text(verbatim: label(now: model.currentDate, detail: detail)).monospacedDigit()
                        }
                        .fixedSize()
                    }
                }
            }
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .foregroundStyle(Color(hex: 0x241708))
            .background(Capsule().fill(LinearGradient(
                colors: [Color(hex: 0xEBC57E), Color(hex: 0xB9873C)], startPoint: .top, endPoint: .bottom
            )))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: status.isMonarch ? "Konec tahu, monarcha si lízne kartu" : "Konec tahu"))
    }

    /// Od nejdelšího popisku po nejkratší: „Tah 3 · 2:00 · Konec tahu“ → bez času → jen „Konec“.
    private enum Detail: CaseIterable { case full, noTimer, short }

    private func label(now: Date, detail: Detail) -> String {
        let finish = status.isMonarch ? "Konec · lízni kartu" : "Konec tahu"
        if detail == .short { return status.isMonarch ? "Konec · lízni" : "Konec" }
        var parts = ["Tah \(status.turn ?? 1)"]
        if detail == .full, let start = status.turnStartedAt {
            let seconds = max(0, Int(now.timeIntervalSince(start)))
            parts.append(String(format: "%d:%02d", seconds / 60, seconds % 60))
        }
        parts.append(finish)
        return parts.joined(separator: " · ")
    }
}
