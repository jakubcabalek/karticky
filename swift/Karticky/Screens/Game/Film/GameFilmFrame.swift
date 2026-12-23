import KartickyCore
import KartickyUI
import SwiftUI

/// Jeden snímek filmu hry. Závisí jen na čase, takže stejný pohled přehrává obrazovka i kreslí video.
/// Vždy tmavý a v pevné velikosti `size` (na výšku 9 : 16).
struct GameFilmFrame: View {
    let film: GameFilm
    let script: FilmScript
    let seconds: Double
    /// Karta velitele vítěze (stažená předem, video na obrázky nečeká).
    var winnerCard: UIImage?

    static let size = CGSize(width: 360, height: 640)

    var body: some View {
        ZStack {
            background
            switch script.scene(at: seconds) {
            case let .intro(progress): intro(progress)
            case let .race(time, moment, progress): race(time: time, moment: moment, progress: progress)
            case let .finale(progress): finale(progress)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    private var background: some View {
        ZStack {
            Color(hex: 0x0A0B0E)
            RadialGradient(
                colors: [film.winner.color.filmColor.opacity(0.34), .clear], center: .init(x: 0.5, y: 0.25), startRadius: 0, endRadius: 420
            )
        }
    }

    // MARK: - Úvod

    private func intro(_ progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: subtitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
            Text("Film hry")
                .font(.cinzelFixed(44))
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(film.players.enumerated()), id: \.element.id) { index, player in
                    let shown = ease((progress - 0.12 - Double(index) * 0.09) / 0.25)
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 3).fill(player.color.filmColor).frame(width: 6, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: player.name).font(.system(size: 20, weight: .bold))
                            if let deck = player.commanderName ?? player.deck?.name {
                                Text(verbatim: deck).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
                            }
                        }
                        .lineLimit(1)
                    }
                    .opacity(shown)
                    .offset(x: 40 * (1 - shown))
                }
            }
            .padding(.top, 12)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// „Commander · 9. 12. 2026“
    private var subtitle: String {
        let date = parseISODate(film.startedAt)?.formatted(.dateTime.day().month(.defaultDigits).year().locale(Locale(identifier: "cs_CZ")))
        return [film.format, date].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Křivky

    private func race(time: Double, moment: Int?, progress: Double) -> some View {
        let point = film.point(at: time)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(film.players.enumerated()), id: \.element.id) { seat, player in
                    HStack(spacing: 10) {
                        Circle().fill(player.color.filmColor).frame(width: 12, height: 12)
                        Text(verbatim: player.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(verbatim: "\(point.life[seat])").font(.cinzelFixed(24)).monospacedDigit()
                    }
                    .opacity(point.out[seat] ? 0.32 : 1)
                }
            }
            GameFilmChart(film: film, time: time, focus: moment.map { film.moments[$0] })
                .frame(maxHeight: .infinity)
                .padding(.vertical, 18)
            ZStack(alignment: .leading) {
                if let moment {
                    caption(film.moments[moment], progress: progress)
                } else if let turn = point.turn {
                    Text("Tah \(turn)")
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 88)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 40)
    }

    private func caption(_ moment: FilmMoment, progress: Double) -> some View {
        let shown = ease(progress / FilmScript.captionMotion)
        let color = film.players.first { $0.id == moment.playerId }?.color.filmColor ?? .white
        return HStack(spacing: 14) {
            Image(systemName: moment.kind.symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: film.title(moment)).font(.cinzelFixed(21)).lineLimit(2).minimumScaleFactor(0.7)
                Text(verbatim: film.detail(moment))
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.09)))
        .opacity(shown)
        .offset(y: 16 * (1 - shown))
    }

    // MARK: - Závěr

    private func finale(_ progress: Double) -> some View {
        let shown = ease(progress / FilmScript.finaleMotion)
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            if let winnerCard {
                Image(uiImage: winnerCard)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(height: 270)
                    .rotationEffect(.degrees(-3 + 3 * shown))
            } else {
                Image(systemName: "trophy.fill").font(.system(size: 84)).foregroundStyle(film.winner.color.filmColor)
            }
            Text(verbatim: film.winner.name).font(.cinzelFixed(40)).lineLimit(1).minimumScaleFactor(0.5)
            if film.headline != "Vítězí \(film.winner.name)" {
                Text(verbatim: film.headline).font(.system(size: 19, weight: .semibold)).multilineTextAlignment(.center)
            } else {
                Text("Vítěz hry").font(.system(size: 19, weight: .semibold))
            }
            Text(verbatim: summary).font(.system(size: 14)).foregroundStyle(.white.opacity(0.65))
            Spacer(minLength: 0)
            Text(verbatim: winnerCard == nil ? "Kartičky" : "Kartičky · Obrázek karty: Scryfall, © Wizards of the Coast")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(28)
        .scaleEffect(0.92 + 0.08 * shown)
        .opacity(shown)
    }

    /// „4 hráči · 23 tahů · 1 h 48 min“
    private var summary: String {
        let count = film.players.count
        var parts = ["\(count) " + czechPlural(count, "hráč", "hráči", "hráčů")]
        if let turns = film.turns { parts.append("\(turns) " + czechPlural(turns, "tah", "tahy", "tahů")) }
        if let minutes = film.minutes { parts.append(minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min") }
        return parts.joined(separator: " · ")
    }

    private func ease(_ value: Double) -> Double {
        let clamped = min(1, max(0, value))
        return 1 - pow(1 - clamped, 3)
    }
}

/// Křivky životů všech hráčů do času `time`; moment, u kterého film stojí, má na křivce kroužek.
struct GameFilmChart: View {
    let film: GameFilm
    let time: Double
    let focus: FilmMoment?

    var body: some View {
        Canvas { context, size in
            let range = film.lifeRange
            let span = Double(range.upperBound - range.lowerBound)
            func place(_ time: Double, _ life: Int) -> CGPoint {
                CGPoint(x: 8 + (size.width - 16) * time, y: 8 + (size.height - 16) * (1 - Double(life - range.lowerBound) / span))
            }
            var floor = Path()
            floor.move(to: place(0, 0))
            floor.addLine(to: place(1, 0))
            context.stroke(floor, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))

            // Vítěz se kreslí poslední, ať je navrchu.
            let order = film.players.indices.sorted { !isWinner($0) && isWinner($1) }
            for seat in order {
                let color = film.players[seat].color.filmColor
                var line = Path()
                var last = place(0, film.points[0].life[seat])
                line.move(to: last)
                var out = false
                for point in film.points.dropFirst() where point.time <= time && !out {
                    last = place(point.time, point.life[seat])
                    line.addLine(to: last)
                    out = point.out[seat] && film.points.last?.out[seat] == true
                }
                if !out {
                    // Mezi změnami životy stojí, čára běží rovně dál.
                    last.x = place(time, 0).x
                    line.addLine(to: last)
                }
                context.stroke(
                    line, with: .color(color.opacity(out ? 0.45 : 1)),
                    style: StrokeStyle(lineWidth: isWinner(seat) ? 5 : 3, lineCap: .round, lineJoin: .round)
                )
                let dot = isWinner(seat) ? 7.0 : 5.0
                let dotRect = CGRect(x: last.x - dot, y: last.y - dot, width: dot * 2, height: dot * 2)
                context.fill(Path(ellipseIn: dotRect), with: .color(color))
            }
            if let focus, let seat = film.seat(focus.playerId) {
                let center = place(focus.time, film.point(at: focus.time).life[seat])
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)), with: .color(.white), lineWidth: 3
                )
            }
        }
        .accessibilityHidden(true)
    }

    private func isWinner(_ seat: Int) -> Bool { film.players[seat].id == film.winner.id }
}

extension FilmMoment.Kind {
    var symbol: String {
        switch self {
        case .low: "arrow.turn.right.up"
        case .lead: "crown.fill"
        case .hit: "bolt.fill"
        case .out: "xmark.circle.fill"
        }
    }
}

extension PlayerColor {
    /// Barva křivky na tmavém pozadí: černá mana by zanikla, proto světlejší fialovošedá.
    var filmColor: Color { self == .black ? Color(hex: 0xB9A7D6) : swatch }
}

#if DEBUG
extension GameLog {
    /// Ukázková dohraná hra: Bára to otočí ze 4 životů.
    static var preview: GameLog {
        func at(_ minutes: Double) -> String { isoString(Date(timeIntervalSince1970: 1_796_842_800 + minutes * 60)) }
        var game = LifeGame(players: 4, format: .commander, names: ["Kuba", "Eva", "Tomáš", "Bára"], now: at(0))
        game.startTurns(with: "p1", at: at(0))
        let steps: [(String, Int)] = [
            ("p4", -6), ("p1", -5), ("p4", -9), ("p3", 4), ("p2", -3), ("p4", -12), ("p1", -11), ("p4", -9), ("p3", -14), ("p4", 14),
            ("p1", -24), ("p4", 9), ("p3", -13), ("p2", -8)
        ]
        for (index, step) in steps.enumerated() {
            game.changeLife(step.0, by: step.1, at: at(Double(index) * 3 + 2))
            game.endTurn(at: at(Double(index) * 3 + 3))
        }
        game.changeCommanderDamage("p3", from: "p4", by: 17, at: at(46))
        game.changeCommanderDamage("p2", from: "p4", by: 12, at: at(48))
        game.changeCommanderDamage("p2", from: "p4", by: 9, at: at(52))
        return GameLog(game: game)
    }
}

#Preview {
    if let film = GameFilm(.preview) { GameFilmFrame(film: film, script: FilmScript(film), seconds: 8) }
}
#endif
