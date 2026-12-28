import KartickyCore
import KartickyUI
import SwiftUI

// MARK: - Části panelu

/// Životy v Cinzelu s bublinou rychlých změn („−3“), která po chvíli zmizí.
struct LifeNumber: View {
    @Environment(GameModel.self) private var model
    let player: LifePlayer
    let side: CGFloat
    /// Kdy se bublina naposledy přepočítala. Jen po změně hry a jednou po vypršení okna,
    /// ne v pravidelném taktu (dřív 2× za sekundu v každém panelu po celou hru = baterka).
    @State private var now = Date()

    var body: some View {
        Text(verbatim: "\(player.life)")
            .font(.displayFixed(side * 0.46, condensed: true))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(player.life)))
            .animation(.snappy(duration: 0.2), value: player.life)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .overlay(alignment: .topTrailing) {
                Group {
                    let delta = model.game.recentDelta(player.id, now: max(now, model.currentDate))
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
            // Nová změna: přepočítat hned a znovu, až okno sčítání (1,5 s) vyprší a bublina má zmizet.
            .task(id: model.game.history.first) {
                now = Date()
                try? await Task.sleep(for: .seconds(1.6))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { now = Date() }
            }
            .allowsHitTesting(false)
    }
}

/// Polovina panelu: ťuknutí ±1, podržení ±10 a dál po 10, dokud prst drží.
/// Se `swipe` přejetí prstem nahoru nebo dolů (svisle, aspoň 36 bodů) nic nepřičte a jen ohlásí
/// směr: −1 nahoru, 1 dolů (v souřadnicích panelu, takže i u natočeného hráče „jeho“ nahoru).
struct LifeTapZone: View {
    let step: Int
    let symbol: String
    let alignment: Alignment
    let change: (Int) -> Void
    var swipe: ((Int) -> Void)?

    @State private var hold: Task<Void, Never>?
    @State private var repeated = false
    @State private var pressed = false
    @State private var swiped = false
    /// Prst je na displeji. Na rozdíl od `onEnded` se vrátí na false i při zrušeném gestu
    /// (druhý prst, otevřený list, systémové gesto), takže podržení nikdy nepřičítá dál samo.
    @GestureState private var touching = false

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
                    .updating($touching) { _, touching, _ in touching = true }
                    .onChanged { value in
                        start()
                        detectSwipe(value.translation)
                    }
                    .onEnded { _ in finish() }
            )
            .accessibilityHidden(true)
            // Zrušené gesto nezavolá `onEnded`: podržení by pak přidávalo po 10 donekonečna
            // (soupeř měl po chvíli 99 životů, i v nové hře). Normální konec už `hold` vynuloval.
            .onChange(of: touching) { _, touching in
                guard !touching else { return }
                Task { if hold != nil { reset() } }
            }
            .onDisappear(perform: reset)
    }

    private func detectSwipe(_ translation: CGSize) {
        guard let swipe, !swiped, !repeated else { return }
        let vertical = abs(translation.height)
        guard vertical >= 36, vertical > abs(translation.width) * 1.3 else { return }
        swiped = true
        hold?.cancel()
        pressed = false
        swipe(translation.height < 0 ? -1 : 1)
    }

    private func start() {
        guard hold == nil, !swiped else { return }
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

    /// Konec bez započítání ťuknutí: gesto se zrušilo nebo panel zmizel.
    private func reset() {
        hold?.cancel()
        hold = nil
        pressed = false
        repeated = false
        swiped = false
    }

    private func finish() {
        hold?.cancel()
        hold = nil
        pressed = false
        if !repeated && !swiped { change(step) }
        swiped = false
    }
}

/// Stránka commander damage v panelu hráče: kolik mu dal jeden velitel (velké číslo), jeho barva
/// a ilustrace na pozadí, kolik ten velitel rozdal všem a životy hráče, které se ťuknutím mění s ním.
struct CommanderDamagePage: View {
    @Environment(GameModel.self) private var model
    let player: LifePlayer
    let source: CommanderDamageSource
    let pages: [PanelPage]
    let current: PanelPage
    let side: CGFloat

    var body: some View {
        let game = model.game
        let dealer = game.player(source.playerId)
        let damage = player.commanderDamage[source.key] ?? 0
        let lethal = LifeGame.commanderDamageToLose
        let dealt = game.commanderDamageDealt(by: source)
        let name = dealer?.name ?? "?"
        let own = source.playerId == player.id
        VStack(spacing: side * 0.02) {
            Text(verbatim: "COMMANDER DAMAGE")
                .font(.caption2.weight(.heavy))
                .tracking(1.5)
                .opacity(0.75)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 6) {
                if let dealer {
                    Circle().fill(dealer.color.swatch).frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                }
                // „Kuba → Tomáš“: kdo komu, bez skloňování jmen („od Kuba“ by neznělo česky).
                Text(verbatim: "\(own ? "vlastní velitel" : name)\(source.partner ? " (partner)" : "") → \(player.name)")
                    .font(.cinzelFixed(max(12, side * 0.07)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(verbatim: "\(damage)")
                .font(.displayFixed(side * 0.4, condensed: true))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(damage)))
                .animation(.snappy(duration: 0.2), value: damage)
                .foregroundStyle(damage >= 15 ? Color(hex: 0xFFB4A0) : .white)
                .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            HStack(spacing: 6) {
                chip("shield.lefthalf.filled", "\(damage)/\(lethal)", alarm: damage >= 15)
                chip(dealer?.infect == true ? "drop.fill" : "heart.fill",
                     dealer?.infect == true ? "\(player.counter(.poison))/\(LifeGame.poisonToLose)" : "\(player.life)",
                     alarm: false)
                if !own && dealt > damage { chip("sum", "\(name) celkem \(dealt)", alarm: false) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            PageDots(pages: pages, current: current)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, side * 0.14)
        .padding(.vertical, 8)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func chip(_ symbol: String, _ text: String, alarm: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            Text(verbatim: text).font(.caption2.weight(.bold)).monospacedDigit()
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(alarm ? Color(hex: 0x7A1F14, opacity: 0.8) : .black.opacity(0.32)))
    }
}

/// Stránka panelu hráče, kterou se listuje přejetím prstem přes životy.
enum PanelPage: Hashable {
    case life
    case commander(CommanderDamageSource)
    case counter(CounterKind)
}

extension CounterKind {
    /// Ikona žetonu ve štítcích a v tečkách stránek.
    var symbol: String {
        switch self {
        case .poison: "drop.fill"
        case .energy: "bolt.fill"
        case .experience: "star.fill"
        case .rad: "atom"
        case .storm: "tornado"
        case .commanderCasts: "crown"
        case .partnerCasts: "person.2.fill"
        }
    }

    /// Nádech pozadí stránky žetonu, ať je na první pohled jasné, že to nejsou životy.
    var tint: Color {
        switch self {
        case .poison: Color(hex: 0x2F7A2A)
        case .energy: Color(hex: 0xC9861A)
        case .experience: Color(hex: 0x2A6F8F)
        case .rad: Color(hex: 0x8FA51E)
        case .storm: Color(hex: 0x4A5A6E)
        case .commanderCasts, .partnerCasts: Color(hex: 0xB9873C)
        }
    }
}

/// Stránka žetonu v panelu hráče: jméno žetonu, velké číslo a krátká nápověda (u jedu „x/10“,
/// u daně kolik teď stojí velitel navíc). Ťuknutí ±1, podržení ±10 jako u životů.
struct CounterPage: View {
    let player: LifePlayer
    let kind: CounterKind
    let pages: [PanelPage]
    let current: PanelPage
    let side: CGFloat

    var body: some View {
        let value = player.counter(kind)
        let alarm = kind == .poison && value >= 7
        VStack(spacing: side * 0.02) {
            Text(verbatim: kind.label.uppercased())
                .font(.caption2.weight(.heavy))
                .tracking(1.5)
                .opacity(0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.system(size: max(11, side * 0.06), weight: .bold))
                Text(verbatim: player.name)
                    .font(.cinzelFixed(max(12, side * 0.07)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(verbatim: "\(value)")
                .font(.displayFixed(side * 0.4, condensed: true))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
                .animation(.snappy(duration: 0.2), value: value)
                .foregroundStyle(alarm ? Color(hex: 0xFFB4A0) : .white)
                .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            Text(verbatim: detail(value))
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(alarm ? Color(hex: 0x7A1F14, opacity: 0.8) : .black.opacity(0.32)))
            PageDots(pages: pages, current: current)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, side * 0.14)
        .padding(.vertical, 8)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func detail(_ value: Int) -> String {
        switch kind {
        case .poison: "\(value)/\(LifeGame.poisonToLose) = prohra"
        case .commanderCasts: "daň +\(player.commanderTax())"
        case .partnerCasts: "daň +\(player.commanderTax(partner: true))"
        case .storm: "kouzla v tomto tahu"
        case .energy: "platíš jí {E}"
        case .experience: "experience counters"
        case .rad: "mletí na začátku hlavní fáze"
        }
    }
}

/// Tečky stránek panelu: srdce pro životy, tečka v barvě velitele pro commander damage, ikona žetonu.
struct PageDots: View {
    @Environment(GameModel.self) private var model
    let pages: [PanelPage]
    let current: PanelPage

    var body: some View {
        HStack(spacing: 5) {
            ForEach(pages, id: \.self) { page in
                Group {
                    switch page {
                    case .life: Image(systemName: "heart.fill").font(.system(size: 7, weight: .bold))
                    case .commander(let source):
                        Circle().fill(model.game.player(source.playerId)?.color.swatch ?? .white).frame(width: 6, height: 6)
                    case .counter(let kind): Image(systemName: kind.symbol).font(.system(size: 7, weight: .bold))
                    }
                }
                .opacity(page == current ? 1 : 0.4)
                .scaleEffect(page == current ? 1.3 : 1)
            }
        }
        .frame(height: 10)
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
            .foregroundStyle(gold ? Color.kartickyOnAccent : .white)
            .background(Capsule().fill(gold ? AnyShapeStyle(LinearGradient(
                colors: [.kartickyAccentBright, .kartickyAccentFill], startPoint: .top, endPoint: .bottom
            )) : AnyShapeStyle(Color.black.opacity(0.3))))
    }
}

/// Štítky žetonů pod životy (jen nenulové): jed, commander damage od každého velitele zvlášť
/// (tečka v jeho barvě), daň … Když se všechny nevejdou, commander damage se sbalí na nejvyšší.
/// V Commanderu bez zranění od velitele nápověda, že přejetím prstem se zadává commander damage.
struct CounterChips: View {
    @Environment(GameModel.self) private var model
    let player: LifePlayer
    let showsTax: Bool

    var body: some View {
        let full = items(perSource: true)
        if !full.isEmpty {
            ViewThatFits(in: .horizontal) {
                row(full)
                row(items(perSource: false))
            }
            .lineLimit(1)
        }
    }

    private func row(_ chips: [Chip]) -> some View {
        HStack(spacing: 5) {
            ForEach(chips, id: \.id) { chip in
                HStack(spacing: 3) {
                    if let swatch = chip.swatch {
                        Circle().fill(swatch).frame(width: 8, height: 8)
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 0.5))
                    }
                    Image(systemName: chip.symbol).font(.system(size: 10, weight: .bold))
                    Text(verbatim: chip.text).font(.caption2.weight(.bold)).monospacedDigit()
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(chip.alarm ? Color(hex: 0x7A1F14, opacity: 0.8) : .black.opacity(0.28)))
                .opacity(chip.hint ? 0.6 : 1)
            }
        }
        .fixedSize()
    }

    private struct Chip {
        let id: String
        let symbol: String
        let text: String
        var alarm = false
        var swatch: Color?
        var hint = false
    }

    private func items(perSource: Bool) -> [Chip] {
        var chips: [Chip] = []
        let game = model.game
        let poison = player.counter(.poison)
        if poison > 0 { chips.append(Chip(id: "poison", symbol: "drop.fill", text: "\(poison)/10", alarm: poison >= 7)) }
        let received = game.commander ? game.commanderDamageReceived(by: player.id) : []
        if perSource {
            for entry in received {
                chips.append(Chip(
                    id: "cmd-\(entry.source.key)", symbol: "shield.lefthalf.filled",
                    text: entry.source.partner ? "\(entry.damage) P" : "\(entry.damage)",
                    alarm: entry.damage >= 15, swatch: game.player(entry.source.playerId)?.color.swatch
                ))
            }
        } else if player.maxCommanderDamage > 0 {
            let damage = player.maxCommanderDamage
            chips.append(Chip(id: "cmd", symbol: "shield.lefthalf.filled", text: "\(damage)/21", alarm: damage >= 15))
        }
        // Nápověda k přejetí prstem, dokud hráč nemá žádné commander damage (mimo Commander žádný žeton).
        let untouched = game.commander ? received.isEmpty : CounterKind.allCases.allSatisfy { player.counter($0) == 0 }
        if perSource && untouched && game.players.count > 1 {
            chips.append(Chip(
                id: "hint", symbol: "chevron.up.chevron.down", text: game.commander ? "commander, jed…" : "jed, energie…", hint: true
            ))
        }
        if showsTax && player.commanderTax() > 0 { chips.append(Chip(id: "tax", symbol: "crown", text: "+\(player.commanderTax())")) }
        if player.counter(.energy) > 0 { chips.append(Chip(id: "energy", symbol: "bolt.fill", text: "\(player.counter(.energy))")) }
        if player.counter(.experience) > 0 { chips.append(Chip(id: "xp", symbol: "star.fill", text: "\(player.counter(.experience))")) }
        if player.counter(.rad) > 0 { chips.append(Chip(id: "rad", symbol: "atom", text: "\(player.counter(.rad))")) }
        if player.counter(.storm) > 0 { chips.append(Chip(id: "storm", symbol: "tornado", text: "\(player.counter(.storm))")) }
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

/// Světlá hrana panelu; hráč na tahu ji má silnější, při losování a vítězství září.
struct PanelFrame: View {
    let status: PanelStatus

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let glowing = status.isSpotlit || status.isWinner
        let active = status.isActive && status.defeat == nil
        ZStack {
            shape.strokeBorder(
                Color.white.opacity(glowing ? 1 : active ? 0.9 : 0.14),
                lineWidth: glowing ? 4 : active ? 3 : 1
            )
                .shadow(color: Color.white.opacity(glowing ? 0.8 : active ? 0.35 : 0), radius: 12)
        }
        .animation(.easeOut(duration: 0.15), value: glowing)
        .allowsHitTesting(false)
    }
}

/// „Konec tahu“ v panelu hráče na tahu: číslo tahu a jak dlouho tah běží, s časovačem na tah kolik
/// zbývá (posledních deset sekund a přes čas červeně). Monarcha dostane připomínku, že si na začátku
/// závěrečné fáze lízne kartu (pravidlo 724.1).
struct EndTurnButton: View {
    let status: PanelStatus
    /// Čas tahu podle hodin hry (`GameModel.clock`), ne podle TimelineView: náhledy a snapshoty mají pevný čas.
    @Environment(GameModel.self) private var model
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Na úzkých panelech (5–6 hráčů, velké písmo) se popisek zkracuje, aby se nikdy neořízl.
            // TimelineView jen překresluje každou sekundu; čas bere z hodin hry.
            TimelineView(.periodic(from: model.game.timerTick, by: 1)) { _ in
                let remaining = turnRemaining
                let alarm = remaining.map(TimerTone.isAlarm) ?? false
                ViewThatFits(in: .horizontal) {
                    ForEach(labels(remaining: remaining), id: \.self) { label in
                        HStack(spacing: 6) {
                            Image(systemName: isPaused ? "pause.fill" : "hourglass")
                            Text(verbatim: label).monospacedDigit()
                        }
                        .fixedSize()
                    }
                }
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .foregroundStyle(alarm ? Color.white : Color.kartickyOnAccent)
                .background(Capsule().fill(LinearGradient(
                    colors: alarm ? [TimerTone.alarm, TimerTone.alarm] : [.kartickyAccentBright, .kartickyAccentFill],
                    startPoint: .top, endPoint: .bottom
                )))
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: status.isMonarch ? "Konec tahu, monarcha si lízne kartu" : "Konec tahu"))
        .accessibilityValue(Text(verbatim: turnRemaining.map(timerText) ?? ""))
    }

    /// Zbývající čas tahu; nil bez časovače na tah.
    private var turnRemaining: TimeInterval? {
        guard model.game.timer?.mode == .turn else { return nil }
        return model.game.timerRemaining(at: model.currentDate)
    }

    private var isPaused: Bool { turnRemaining != nil && model.game.timer?.isPaused == true }

    /// Od nejdelšího popisku po nejkratší: „Tah 3 · 2:00 · Konec tahu“ → bez času → jen „Konec“.
    /// S časovačem zůstává čas i v nejkratším.
    private func labels(remaining: TimeInterval?) -> [String] {
        let turn = "Tah \(status.turn ?? 1)"
        let finish = status.isMonarch ? "Konec · lízni kartu" : "Konec tahu"
        let short = status.isMonarch ? "Konec · lízni" : "Konec"
        if let remaining {
            let time = timerText(remaining)
            return ["\(turn) · \(time) · \(finish)", "\(time) · \(finish)", "\(time) · \(short)", time]
        }
        guard let start = status.turnStartedAt else { return ["\(turn) · \(finish)", short] }
        let seconds = max(0, Int(model.currentDate.timeIntervalSince(start)))
        let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
        return ["\(turn) · \(time) · \(finish)", "\(turn) · \(finish)", short]
    }
}
