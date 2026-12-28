import KartickyCore
import KartickyUI
import SwiftUI
import UIKit

/// Hra (docs/redesign/Hra.dc.html): panely 1–6 hráčů v přechodech barev many, rozsazené kolem
/// stolu (protější řada otočená, u 5–6 hráčů i hráči po stranách), uprostřed zlacená kapsle
/// (Zpět, kostky, Kdo začne?, nastavení, zavřít). Obrazovka během hry nezhasíná.
/// Otevírá se přes celou obrazovku ze záložky Hra (`GameHubScreen`).
struct LifeScreen: View {
    @Environment(GameModel.self) private var model
    @Environment(StatsModel.self) private var stats
    /// Sdílený stůl (v náhledech a snímcích chybí).
    @Environment(SharedTable.self) private var sharedTable: SharedTable?
    /// Zavře počítadlo (hra zůstane uložená) a vrátí se na záložku Hra.
    private let onClose: () -> Void

    @State private var trayPlayer: String?
    @State private var sheet: GameSheet?
    @State private var controlsOpen = true
    /// Krátké potvrzení, že se výsledek zapsal do Statistik.
    @State private var recorded = false
    @State private var film: OpenFilm?

    enum GameSheet: String, Identifiable {
        case dice, setup
        var id: String { rawValue }
    }

    /// `opensSetup`: počítadlo se otevře rovnou s Nastavením hry („Nová hra“ ze záložky Hra).
    init(opensSetup: Bool = false, onClose: @escaping () -> Void = {}) {
        self.onClose = onClose
        _sheet = State(initialValue: opensSetup ? .setup : nil)
    }

    var body: some View {
        let game = model.game
        // Sdílený stůl: každý má svůj telefon, takže nic není vzhůru nohama a vlastní panel je dole.
        let personal = sharedTable?.isActive == true
        let mine = game.players.firstIndex { $0.profileId == stats.profile.id } ?? 0
        let rows = seatRows(game.players.count, upright: personal, first: personal ? mine : 0)
        VStack(spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.index) { seat in
                        if seat.index < game.players.count {
                            SeatView(angle: seat.angle) { panel(game.players[seat.index]) }
                        }
                    }
                }
            }
        }
        .padding(6)
        .background(Color(hex: 0x050608).ignoresSafeArea())
        .overlay { centerControls }
        .overlay(alignment: .center) {
            if game.winner != nil {
                Button { film = OpenFilm(model.log) } label: {
                    Label("Film hry", systemImage: "play.rectangle.fill").font(.subheadline.weight(.bold)).frame(height: 44)
                }
                .buttonStyle(GoldButtonStyle(cornerRadius: 22, horizontalPadding: 18))
                .offset(y: 58)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .overlay(alignment: .center) {
            if recorded {
                VStack(spacing: 4) {
                    Label("Zapsáno do Statistik", systemImage: "chart.bar.fill")
                    if let summary = oddsSummary {
                        Text(verbatim: summary).font(.caption).multilineTextAlignment(.center)
                    }
                }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: 0x101217, opacity: 0.9)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 24)
                    // Pod tlačítkem Film hry; se shrnutím kurzů je štítek vyšší.
                    .offset(y: oddsSummary == nil ? 104 : 128)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Hra je vždy „noční stůl“: tmavé panely i ve světlém režimu.
        .environment(\.colorScheme, .dark)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .dice: DiceSheet(random: model.random)
            case .setup: GameSetupSheet()
            }
        }
        .fullScreenCover(item: $film) { GameFilmScreen(film: $0.film) }
        .sensoryFeedback(.impact(weight: .light), trigger: game.history.first)
        .sensoryFeedback(.success, trigger: game.winner?.id) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: model.spotlight)
        .modifier(TimesUpAlert())
        .onAppear {
            controlsOpen = game.players.count <= 4
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: game.players.count) { _, count in controlsOpen = count <= 4 }
        // Nová hra: otevřené žetony z minulé hry se zavřou, panely ukážou životy.
        .onChange(of: game.startedAt) { trayPlayer = nil }
        // Konec hry (zbyl jeden hráč) se zapíše do Statistik; „Zpět“ zápis zase smaže.
        .onChange(of: game.winner?.id) { _, winner in
            stats.record(model.game)
            guard winner != nil else { return }
            withAnimation(.snappy) { recorded = true }
        }
        .task(id: recorded) {
            guard recorded else { return }
            // Se shrnutím kurzů a tipů je co číst.
            try? await Task.sleep(for: .seconds(oddsSummary == nil ? 3 : 7))
            withAnimation(.snappy) { recorded = false }
        }
        .task(id: controlsOpen) {
            // U 5–6 hráčů kapsle zakrývá panely po stranách: po chvíli se sbalí zpět do drahokamu.
            guard controlsOpen, model.game.players.count > 4 else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { withAnimation(.snappy) { controlsOpen = false } }
        }
    }

    /// „Šance vítěze před hrou: 22 %. Správný tip: Tomáš.“ (jen u hry s kurzy)
    private var oddsSummary: String? {
        stats.matches.first { $0.id == model.game.matchId }?.oddsSummary
    }

    private func panel(_ player: LifePlayer) -> some View {
        let game = model.game
        return PlayerPanel(
            player: player,
            status: PanelStatus(
                defeat: game.defeat(player),
                isWinner: game.winner?.id == player.id,
                isSpotlit: model.spotlight == player.id,
                startsGame: game.firstPlayer == player.id && game.history.isEmpty,
                isMonarch: game.monarch == player.id,
                hasInitiative: game.initiative == player.id,
                showsTax: game.showsCommanderTax,
                turnStartedAt: game.activePlayer == player.id ? game.turnStartedAt.flatMap(parseISODate) : nil,
                turn: game.activePlayer == player.id ? game.turn : nil
            ),
            trayOpen: trayPlayer == player.id,
            // U 2–4 hráčů kapsle uprostřed přesahuje přes vnitřní okraj panelů.
            trayTopInset: controlsOpen && (2...4).contains(game.players.count) ? 24 : 0,
            changeLife: { model.changeLife(player.id, by: $0) },
            toggleTray: {
                withAnimation(.snappy) { trayPlayer = trayPlayer == player.id ? nil : player.id }
            },
            endTurn: { withAnimation(.snappy) { model.endTurn() } }
        )
    }

    // MARK: - Kapsle uprostřed

    private var centerControls: some View {
        Group {
            if controlsOpen {
                GameControls(
                    canUndo: !model.game.history.isEmpty,
                    isPicking: model.isPicking,
                    dayNight: model.game.dayNight,
                    sharing: sharedTable?.isActive == true,
                    showsTimer: model.game.timer != nil && model.game.activePlayer != nil && !model.isPicking,
                    undo: { withAnimation(.snappy) { model.undo() } },
                    dice: { sheet = .dice },
                    pickFirst: { Task { await model.pickFirstPlayer() } },
                    toggleDayNight: { model.change { $0.toggleDayNight() } },
                    setup: { sheet = .setup },
                    close: onClose
                )
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                Button {
                    withAnimation(.snappy) { controlsOpen = true }
                } label: {
                    if model.game.timer?.mode == .game, model.game.activePlayer != nil {
                        // Odpočet celé hry je vidět i se sbaleným ovládáním (limit na tah ukazuje hráč na tahu).
                        GameTimerLabel(symbol: model.game.timer?.isPaused == true ? "pause.fill" : "timer")
                            .background(Capsule().fill(Color(hex: 0x050608)).padding(-3))
                            .frame(minHeight: 46)
                            .contentShape(Rectangle())
                            // Podél mezery mezi panely: naležato by u 5–6 hráčů zakryl jména hráčů po stranách.
                            .rotationEffect(.degrees(90))
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color.kartickyOnAccent)
                            .frame(width: 46, height: 46)
                            .background { GoldFill(cornerRadius: 23) }
                            .overlay(Circle().strokeBorder(Color(hex: 0x050608), lineWidth: 3).padding(-3))
                            .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ovládání hry")
                .transition(.scale.combined(with: .opacity))
            }
        }
    }
}

// MARK: - Rozesazení

/// Místo u stolu: index hráče a natočení panelu (0 = dole, 180 = naproti, ±90 = po stranách).
struct Seat: Hashable {
    let index: Int
    let angle: Double
}

/// Řady panelů od horní. Hráči jdou po směru hodinových ručiček (tahy jdou doleva), hráč 1 vlevo dole.
/// `upright`: telefon jen pro jednoho hráče (sdílený stůl) – žádný panel se neotáčí a vlevo dole sedí
/// hráč `first`, ostatní po směru hry od něj.
func seatRows(_ count: Int, upright: Bool = false, first: Int = 0) -> [[Seat]] {
    let rows = tableSeatRows(count)
    guard upright, count > 0 else { return rows }
    return rows.map { row in row.map { Seat(index: ($0.index + first) % count, angle: 0) } }
}

private func tableSeatRows(_ count: Int) -> [[Seat]] {
    switch count {
    case 1: [[Seat(index: 0, angle: 0)]]
    case 2: [[Seat(index: 1, angle: 180)], [Seat(index: 0, angle: 0)]]
    case 3: [[Seat(index: 1, angle: 180)], [Seat(index: 0, angle: 0), Seat(index: 2, angle: 0)]]
    case 4: [[Seat(index: 1, angle: 180), Seat(index: 2, angle: 180)], [Seat(index: 0, angle: 0), Seat(index: 3, angle: 0)]]
    case 5:
        [[Seat(index: 2, angle: 180), Seat(index: 3, angle: 180)],
         [Seat(index: 1, angle: 90), Seat(index: 4, angle: -90)],
         [Seat(index: 0, angle: 0)]]
    default:
        [[Seat(index: 2, angle: 180), Seat(index: 3, angle: 180)],
         [Seat(index: 1, angle: 90), Seat(index: 4, angle: -90)],
         [Seat(index: 0, angle: 0), Seat(index: 5, angle: 0)]]
    }
}

/// Panel natočený k hráči. Při ±90° se obsahu prohodí šířka a výška, ať vyplní místo.
struct SeatView<Content: View>: View {
    let angle: Double
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            let sideways = abs(angle) == 90
            content
                .frame(
                    width: sideways ? proxy.size.height : proxy.size.width,
                    height: sideways ? proxy.size.width : proxy.size.height
                )
                .rotationEffect(.degrees(angle))
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}

// MARK: - Ovládání

/// Zlacená kapsle uprostřed: Zpět, kostky, Kdo začne?, den/noc, nastavení, zavřít.
struct GameControls: View {
    let canUndo: Bool
    let isPicking: Bool
    let dayNight: DayNight?
    /// Telefon je u sdíleného stolu: u nastavení svítí zelená tečka.
    var sharing = false
    /// Běží hra s časovačem: místo „Kdo začne?“ je zbývající čas s pauzou.
    var showsTimer = false
    let undo: () -> Void
    let dice: () -> Void
    let pickFirst: () -> Void
    let toggleDayNight: () -> Void
    let setup: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            iconButton("arrow.uturn.backward", label: "Zpět", action: undo).disabled(!canUndo).opacity(canUndo ? 1 : 0.4)
            iconButton("dice", label: "Kostky a mince", action: dice)
            if showsTimer {
                GameTimerButton()
            } else {
                Button(action: pickFirst) {
                    Text("Kdo začne?")
                        .font(.footnote.weight(.bold))
                        .lineLimit(1)
                        .frame(height: 44)
                }
                .buttonStyle(GoldButtonStyle(cornerRadius: 22, horizontalPadding: 12))
                .disabled(isPicking)
            }
            if let dayNight {
                let isDay = dayNight == .day
                iconButton(isDay ? "sun.max.fill" : "moon.stars.fill", label: isDay ? "Den" : "Noc", action: toggleDayNight)
                    .foregroundStyle(isDay ? Color(hex: 0xF2C14E) : Color(hex: 0x9DB8E8))
            }
            iconButton("slider.horizontal.3", label: sharing ? "Nastavení hry, stůl je sdílený" : "Nastavení hry", action: setup)
                .overlay(alignment: .topTrailing) {
                    if sharing {
                        Circle().fill(Color(hex: 0x5BC07A)).frame(width: 8, height: 8).offset(x: -6, y: 8).allowsHitTesting(false)
                    }
                }
            iconButton("xmark", label: "Zavřít počítadlo, hra zůstane uložená", action: close)
        }
        .padding(5)
        .background {
            Capsule()
                .fill(Color(hex: 0x101217, opacity: 0.88))
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 15, y: 10)
        }
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
    }

    private func iconButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

#if DEBUG
#Preview("4 hráči") { LifeScreen().environment(GameModel.preview()).environment(StatsModel.preview()) }
#Preview("2 hráči") { LifeScreen().environment(GameModel.preview(players: 2)).environment(StatsModel.preview()) }
#Preview("6 hráčů") { LifeScreen().environment(GameModel.preview(players: 6)).environment(StatsModel.preview()) }
#endif
