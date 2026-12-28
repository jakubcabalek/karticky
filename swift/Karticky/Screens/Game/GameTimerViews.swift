import AudioToolbox
import KartickyCore
import KartickyUI
import SwiftUI

/// Barva časovače: posledních deset sekund a přes čas červeně.
enum TimerTone {
    static let alarmFrom: TimeInterval = 10
    static let alarm = Color(hex: 0xC8321F)

    static func isAlarm(_ remaining: TimeInterval) -> Bool { remaining <= alarmFrom }
}

/// Zbývající čas v ovládání hry. Během hry je na místě „Kdo začne?“; ťuknutí časovač zastaví a zase pustí.
struct GameTimerButton: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        let paused = model.game.timer?.isPaused == true
        Button { model.toggleTimerPause() } label: {
            GameTimerLabel(symbol: paused ? "play.fill" : "pause.fill")
                .padding(.horizontal, 12)
                .frame(minWidth: 96, minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(model.game.winner != nil)
        .accessibilityLabel(paused ? "Pustit časovač" : "Zastavit časovač")
        .accessibilityValue(Text(verbatim: model.game.timerRemaining(at: model.currentDate).map(timerText) ?? ""))
    }
}

/// Ikona a zbývající čas v kapsli.
struct GameTimerLabel: View {
    @Environment(GameModel.self) private var model
    let symbol: String

    var body: some View {
        // Překresluje se v celých sekundách od začátku odpočtu, čas bere z hodin hry.
        TimelineView(.periodic(from: model.game.timerTick, by: 1)) { _ in
            let remaining = model.game.timerRemaining(at: model.currentDate) ?? 0
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.caption.weight(.bold))
                Text(verbatim: timerText(remaining)).font(.subheadline.weight(.bold)).monospacedDigit()
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .foregroundStyle(Color.white)
            .background(Capsule().fill(TimerTone.isAlarm(remaining) ? TimerTone.alarm : Color.white.opacity(0.14)))
        }
    }
}

extension LifeGame {
    /// Od kdy tikají sekundy, ať se čas přepíná přesně a žádnou nepřeskočí.
    var timerTick: Date { (timer?.since ?? turnStartedAt).flatMap(parseISODate) ?? .now }
}

/// Upozorní, když čas vyprší: zvuk a zavibrování. Tah se sám neukončí.
struct TimesUpAlert: ViewModifier {
    @Environment(GameModel.self) private var model
    @State private var timesUp = 0

    func body(content: Content) -> some View {
        content
            .task(id: model.game.timerDeadline) {
                guard let deadline = model.game.timerDeadline else { return }
                let delay = deadline.timeIntervalSince(model.currentDate)
                guard delay > 0 else { return }
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                timesUp += 1
                AudioServicesPlayAlertSound(1005)
            }
            .sensoryFeedback(.warning, trigger: timesUp)
    }
}

/// „Časovač“ v Nastavení hry: platí hned pro rozehranou hru a zůstane i pro další.
struct GameTimerSection: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        Section {
            Picker("Časovač", selection: mode) {
                Text("Vypnutý").tag(GameTimer.Mode?.none)
                Text("Na tah").tag(Optional(GameTimer.Mode.turn))
                Text("Na celou hru").tag(Optional(GameTimer.Mode.game))
            }
            if let timer = model.game.timer {
                Stepper(value: seconds(timer), in: timer.mode.range, step: timer.mode.step) {
                    LabeledContent("Limit", value: limitText(timer))
                }
            }
        } header: {
            Ornament("Časovač")
        } footer: {
            VStack(alignment: .leading, spacing: 4) { footer }
        }
        .kartickyRow()
    }

    @ViewBuilder
    private var footer: some View {
        switch model.game.timer?.mode {
        case .none:
            Text("Odpočet na každý tah, nebo na celou hru.")
        case .turn:
            Text("Každý tah má stejný limit. Po vypršení telefon zapípá a počítá čas navíc, tah ukončuje hráč sám.")
        case .game:
            Text("Jeden odpočet pro celý stůl. Po vypršení telefon zapípá a počítá čas navíc.")
        }
        if model.game.timer != nil, model.game.activePlayer == nil {
            Text("Spustí se, jakmile vylosuješ, kdo začne.")
        }
    }

    private var mode: Binding<GameTimer.Mode?> {
        Binding(get: { model.game.timer?.mode }, set: { model.setTimer($0) })
    }

    private func seconds(_ timer: GameTimer) -> Binding<Int> {
        Binding(get: { timer.seconds }, set: { model.setTimer(timer.mode, seconds: $0) })
    }

    private func limitText(_ timer: GameTimer) -> String {
        timer.mode == .turn ? "\(timerText(Double(timer.seconds))) min" : "\(timer.seconds / 60) min"
    }
}
