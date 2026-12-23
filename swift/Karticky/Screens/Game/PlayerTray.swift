import KartickyCore
import KartickyUI
import SwiftUI

/// Žetony hráče přímo v jeho panelu (natočené k němu): commander damage od každého velitele,
/// jed, daň za velitele, energie, zkušenosti, radiace, storm; monarcha, iniciativa, partner, infect, vzdát se.
struct PlayerTray: View {
    @Environment(GameModel.self) private var model
    let player: LifePlayer
    let showsTax: Bool
    /// Kolik nahoře zakrývá kapsle uprostřed stolu; hlavička s „Hotovo“ začne až pod ní.
    var topInset: CGFloat = 0
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 6) {
                    if model.game.commander { commanderDamage }
                    counterRow(.poison, detail: "\(LifeGame.poisonToLose) = prohra")
                    if showsTax {
                        counterRow(.commanderCasts, detail: "daň +\(player.commanderTax())")
                        if player.partner { counterRow(.partnerCasts, detail: "daň +\(player.commanderTax(partner: true))") }
                    }
                    counterRow(.energy)
                    counterRow(.experience)
                    counterRow(.rad)
                    counterRow(.storm, detail: "kouzla v tomto tahu")
                    toggles
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(.white)
        .background(Color.black.opacity(0.55))
    }

    private var header: some View {
        HStack {
            Text(verbatim: player.name)
                .font(.cinzelFixed(15))
                .lineLimit(1)
            Text(verbatim: "\(player.life)")
                .font(.cinzelFixed(15))
                .foregroundStyle(Color.white)
            Spacer(minLength: 8)
            Button(action: close) {
                Text("Hotovo")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minHeight: 36)
            }
            .buttonStyle(GoldButtonStyle(cornerRadius: 18, horizontalPadding: 14))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .padding(.top, topInset)
    }

    // MARK: - Commander damage

    private var commanderDamage: some View {
        VStack(spacing: 6) {
            Ornament("Commander damage")
            // Soupeři první, vlastní velitel (když ho ovládá soupeř) na konci.
            ForEach(model.game.players.filter { $0.id != player.id } + [player]) { source in
                damageRow(source, partner: false)
                if source.partner { damageRow(source, partner: true) }
            }
            Text("Jen bojové zranění od velitele, i od vlastního, když ho ovládá soupeř. Ubírá životy, "
                + "velitel s infectem dává místo toho jed; 21 od jednoho velitele = prohra.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.65))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func damageRow(_ source: LifePlayer, partner: Bool) -> some View {
        let key = commanderSource(source.id, partner: partner)
        let value = player.commanderDamage[key] ?? 0
        let name: String = source.id == player.id ? String(localized: "Vlastní velitel") : source.name
        let title = [Optional(name), partner ? "partner" : nil, source.infect ? "infect" : nil].compactMap { $0 }
        return StepperRow(
            title: title.count > 1 ? "\(title[0]) (\(title.dropFirst().joined(separator: ", ")))" : name,
            detail: "\(value)/\(LifeGame.commanderDamageToLose)",
            value: value,
            alarm: value >= 15,
            swatch: source.color.swatch,
            change: { model.changeCommanderDamage(player.id, from: key, by: $0) }
        )
    }

    private func counterRow(_ kind: CounterKind, detail: String? = nil) -> some View {
        let value = player.counter(kind)
        return StepperRow(
            title: kind.label, detail: detail, value: value,
            alarm: kind == .poison && value >= 7, swatch: nil,
            change: { model.changeCounter(player.id, kind, by: $0) }
        )
        .accessibilityHint(Text(verbatim: kind.hint))
    }

    // MARK: - Přepínače

    private var toggles: some View {
        let game = model.game
        return VStack(spacing: 6) {
            Ornament("Ve hře")
            HStack(spacing: 6) {
                toggle("Monarcha", "crown.fill", on: game.monarch == player.id) { model.change { $0.toggleMonarch(player.id) } }
                toggle("Iniciativa", "door.left.hand.open", on: game.initiative == player.id) {
                    model.change { $0.toggleInitiative(player.id) }
                }
            }
            HStack(spacing: 6) {
                toggle("Je na tahu", "hourglass", on: game.activePlayer == player.id) { model.makeActive(player.id) }
                if showsTax {
                    toggle("Infect", "drop.fill", on: player.infect) {
                        model.change { $0.setInfect(player.id, !player.infect) }
                    }
                }
            }
            HStack(spacing: 6) {
                if showsTax {
                    toggle("Partner", "person.2.fill", on: player.partner) { model.change { $0.setPartner(player.id, !player.partner) } }
                }
                toggle(player.conceded ? "Zpět do hry" : "Vzdát se", "flag.slash", on: player.conceded) {
                    let now = model.now
                    model.change { $0.setConceded(player.id, !player.conceded, at: now) }
                }
            }
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
                Text(title).lineLimit(1).minimumScaleFactor(0.6)
            }
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(on ? Color.kartickyOnAccent : .white)
                .background {
                    Capsule().fill(on ? AnyShapeStyle(LinearGradient(
                        colors: [.kartickyAccentBright, .kartickyAccentFill], startPoint: .top, endPoint: .bottom
                    )) : AnyShapeStyle(Color.white.opacity(0.12)))
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Řádek s − hodnota +: velká tlačítka pro prsty u stolu.
struct StepperRow: View {
    let title: String
    let detail: String?
    let value: Int
    let alarm: Bool
    let swatch: Color?
    let change: (Int) -> Void

    var body: some View {
        // V úzkém panelu (čtyři hráči) by na popisek vedle tlačítek zbylo pár bodů, proto jde nad ně.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                caption
                Spacer(minLength: 4)
                stepper
            }
            VStack(alignment: .leading, spacing: 0) {
                caption.padding(.top, 6)
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    stepper
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 10)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(title): \(value)"))
        .accessibilityValue(Text(verbatim: detail ?? ""))
        .accessibilityAdjustableAction { direction in change(direction == .increment ? 1 : -1) }
    }

    private var caption: some View {
        HStack(spacing: 8) {
            if let swatch {
                Circle().fill(swatch).frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title).font(.subheadline.weight(.semibold))
                if let detail {
                    Text(verbatim: detail).font(.caption2).foregroundStyle(alarm ? Color(hex: 0xFF8A70) : .white.opacity(0.65))
                }
            }
            .lineLimit(1)
        }
    }

    private var stepper: some View {
        HStack(spacing: 8) {
            stepButton("minus", delta: -1).disabled(value == 0).opacity(value == 0 ? 0.35 : 1)
            Text(verbatim: "\(value)")
                .font(.cinzelFixed(20))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
                .animation(.snappy(duration: 0.2), value: value)
                .frame(minWidth: 34)
                .foregroundStyle(alarm ? Color(hex: 0xFF8A70) : .white)
            stepButton("plus", delta: 1)
        }
    }

    private func stepButton(_ symbol: String, delta: Int) -> some View {
        Button { change(delta) } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
