import KartickyCore
import KartickyUI
import SwiftUI

/// Hodnocení Commander balíčku podle bracketů: co říkají pravidla (Game Changery, ničení zemí,
/// extra tahy, kombinace dvou karet) a simulace 600 her proti balíčkům Bracketu 1, 2 a 3.
struct DeckBracketPanel: View {
    let deck: Deck
    /// Simulace pro testy a náhledy; jinak se spočítá na pozadí.
    var precomputed: BracketSimulation?
    @State private var simulation: BracketSimulation?
    @State private var showsDetails = false

    var body: some View {
        let assessment = assessBracket(deck)
        let simulated = precomputed ?? simulation
        let verdict = max(assessment.minimum, simulated?.playsLike ?? assessment.minimum)
        VStack(alignment: .leading, spacing: 14) {
            Text("Bracket")
                .font(.cinzel(17, relativeTo: .headline))
                .foregroundStyle(Color.kartickyHeading)
            header(verdict)
            summary(assessment, simulated: simulated, verdict: verdict)
            powerSection(deckPower(deck, assessment: assessment))
            rules(assessment)
            simulationSection(simulated)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gildedPanel()
        .task(id: deck) {
            guard precomputed == nil else { return }
            simulation = nil
            let deck = deck
            simulation = await Task.detached(priority: .utility) { simulateBrackets(deck) }.value
        }
    }

    private func header(_ bracket: Int) -> some View {
        let name = bracketName(bracket)
        return HStack(alignment: .center, spacing: 14) {
            Text(verbatim: "\(bracket)")
                .font(.cinzel(34, relativeTo: .largeTitle))
                .foregroundStyle(Color.kartickyPrice)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.kartickyChip))
                .overlay(Circle().strokeBorder(Color.kartickyGoldLine, lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Bracket \(bracket) · \(name.czech)")
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
                Text(verbatim: name.english)
                    .font(.subheadline)
                    .foregroundStyle(Color.kartickyMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func summary(_ assessment: BracketAssessment, simulated: BracketSimulation?, verdict: Int) -> some View {
        Text(verbatim: bracketDescription(verdict))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        if let simulated, simulated.playsLike > assessment.minimum {
            note(
                "Podle karet by stačil Bracket \(assessment.minimum), ale v simulaci hraje jako Bracket \(simulated.playsLike). "
                    + "Hlas u stolu raději \(verdict).",
                warning: true
            )
        } else if let simulated, simulated.playsLike < assessment.minimum {
            note(
                "Hraje spíš jako Bracket \(simulated.playsLike), ale karty ho podle pravidel řadí aspoň do \(assessment.minimum).",
                warning: false
            )
        }
        if verdict == 2 {
            note(
                "Bracket 1 z karet poznat nejde: je pro balíčky postavené hlavně kolem tématu. Když je to tvůj případ, hlas 1.",
                warning: false
            )
        } else if verdict == 4 {
            note("Jestli je balíček stavěný na soutěžní cEDH metu, patří do Bracketu 5.", warning: false)
        }
    }

    private func note(_ text: String, warning: Bool) -> some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundStyle(warning ? Color.kartickyWarning : Color.kartickyMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Síla a co chybí

    private func powerSection(_ power: DeckPower) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Síla balíčku")
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "\(power.rating)/10")
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.kartickyPrice)
                Text(verbatim: power.playstyle.czech)
                    .font(.subheadline)
                    .foregroundStyle(Color.kartickyHeading)
                Spacer()
                Text(verbatim: String(format: "průměr many %.1f", power.averageManaValue))
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
            }
            .accessibilityElement(children: .combine)
            roleRow("Ramp", power.ramp)
            roleRow("Lízání karet", power.draw)
            roleRow("Odstraňování a interakce", power.removal)
            if !power.fastMana.isEmpty {
                Text(verbatim: "Rychlá mana: \(power.fastMana.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyLore)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(power.advice, id: \.self) { advice in
                Label {
                    Text(verbatim: advice).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lightbulb.fill").foregroundStyle(Color.kartickyWarning)
                }
                .font(.footnote)
            }
            Text("Síla se počítá z karet: křivka, rychlá mana, tutory, Game Changery, kombinace, ramp, lízání a odstraňování.")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func roleRow(_ title: LocalizedStringKey, _ role: DeckRoleCount) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: role.isShort ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(role.isShort ? Color.kartickyWarning : Color.kartickyPositive)
            }
            Spacer()
            Text(verbatim: "\(role.count) z ~\(role.recommended)")
                .monospacedDigit()
                .foregroundStyle(role.isShort ? Color.kartickyWarning : Color.kartickyMuted)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

}

extension DeckBracketPanel {
    // MARK: - Pravidla

    private func rules(_ assessment: BracketAssessment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Podle pravidel")
            ruleRow(
                "Game Changery", value: "\(assessment.gameChangers.count)",
                ok: assessment.gameChangers.isEmpty, cards: assessment.gameChangers,
                hint: "V Bracketu 1–2 žádný, ve 3 nejvýš 3."
            )
            ruleRow(
                "Ničení zemí ve velkém", value: "\(assessment.massLandDenial.count)",
                ok: assessment.massLandDenial.isEmpty, cards: assessment.massLandDenial,
                hint: "Až od Bracketu 4."
            )
            ruleRow(
                "Extra tahy", value: "\(assessment.extraTurns.count)",
                ok: assessment.extraTurns.count <= 1, cards: assessment.extraTurns,
                hint: "V Bracketu 2–3 jen pár a ne za sebou."
            )
            ruleRow(
                "Kombinace dvou karet", value: "\(assessment.combos.count)",
                ok: assessment.combos.isEmpty,
                cards: assessment.combos.map { "\($0.cards.joined(separator: " + ")): \($0.result)" },
                hint: "Od Bracketu 3, brzká (levná) až od 4."
            )
            HStack(alignment: .firstTextBaseline) {
                Text("Tutory")
                Spacer()
                Text(verbatim: "\(assessment.tutors.count)")
                    .monospacedDigit()
                    .foregroundStyle(Color.kartickyMuted)
            }
            .font(.subheadline)
            Text("Tutory bracket od října 2025 neomezují; ty nejsilnější jsou mezi Game Changery.")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
            Text(verbatim: "Seznam Game Changerů podle Wizards of the Coast, stav \(gameChangersUpdated).")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
        }
    }

    private func ruleRow(_ title: LocalizedStringKey, value: String, ok: Bool, cards: [String], hint: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? Color.kartickyPositive : Color.kartickyWarning)
                }
                Spacer()
                Text(verbatim: value)
                    .monospacedDigit()
                    .foregroundStyle(ok ? Color.kartickyMuted : Color.kartickyWarning)
            }
            .font(.subheadline.weight(.semibold))
            if !cards.isEmpty {
                Text(verbatim: cards.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyLore)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(hint)
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Simulace

    @ViewBuilder
    private func simulationSection(_ simulated: BracketSimulation?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Simulace her")
            if let simulated {
                Text(verbatim: "\(simulated.totalGames) her u stolu čtyř hráčů proti balíčkům Bracketu 1, 2 a 3. "
                    + "Vyrovnaný stůl je kolem 25 % výher.")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(simulated.matchups, id: \.bracket) { matchup in
                    matchupRow(matchup)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("Hraje jako")
                    Spacer()
                    Text(verbatim: "Bracket \(simulated.playsLike)")
                        .foregroundStyle(Color.kartickyPrice)
                }
                .font(.subheadline.weight(.semibold))
                if let turn = simulated.typicalFinishTurn {
                    Text(verbatim: "Bez soupeřů balíček obvykle dohraje v \(turn). tahu.")
                        .font(.footnote)
                } else {
                    Text("Bez soupeřů balíček většinou nedohraje do 20. tahu.")
                        .font(.footnote)
                }
                if simulated.comboWins > 0 {
                    Text(verbatim: "Kombinací dvou karet vyhrál \(simulated.comboWins)× z \(simulated.totalGames) her.")
                        .font(.footnote)
                }
                howItWorks
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Simuluji 600 her…")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
    }

    private var howItWorks: some View {
        DisclosureGroup("Jak simulace počítá", isExpanded: $showsDetails) {
            Text("""
                Odhad, ne celá pravidla. Tvůj balíček se odehraje sám: mulligan, jedna země za tah, mana ze zemí a zdrojů, \
                kouzla od zdrojů many a pak od nejdražšího, útok všemi bytostmi (velitel i do 21 commander damage), lízání a \
                ztráta životů z kouzel, kombinace dvou karet. Vyhrává v tahu, kdy srazí tři soupeře na nulu. Soupeři dohrají v \
                délce hry, kterou jejich bracket slibuje (1 aspoň 9 tahů, 2 aspoň 8, 3 aspoň 6), a interakce u stolu každému \
                hru o 0–2 tahy protáhne. Číslo ± je 95% interval: se 200 hrami na bracket se výsledek může o tolik lišit. \
                Tokeny, posilování a efekty bytostí se nepočítají, takže balíčky na tokeny vyjdou slabší, než jsou.
                """)
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .font(.footnote.weight(.semibold))
        .tint(Color.kartickyAccent)
    }

    private func matchupRow(_ matchup: BracketMatchup) -> some View {
        let rate = matchup.winRate
        let tint: Color = rate > 0.4 ? .kartickyWarning : rate < 0.12 ? .kartickyMuted : .kartickyPositive
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Proti Bracketu \(matchup.bracket)")
                Spacer()
                Text(rate, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                Text(verbatim: "±\(Int(((matchup.confidence.upperBound - matchup.confidence.lowerBound) * 50).rounded())) %")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.kartickyMuted)
            }
            .font(.subheadline)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.kartickyChip)
                    Capsule().fill(tint).frame(width: max(2, proxy.size.width * rate))
                    // Značka vyrovnaných 25 %.
                    Rectangle()
                        .fill(Color.kartickyHeading.opacity(0.6))
                        .frame(width: 1.5)
                        .offset(x: proxy.size.width * fairWinRate)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "Proti Bracketu \(matchup.bracket): \(Int((rate * 100).rounded())) % výher"))
    }
}

#if DEBUG
extension BracketSimulation {
    /// Pevný výsledek pro náhledy a snímky (simulace sama běží na pozadí).
    static let preview = BracketSimulation(
        matchups: [
            BracketMatchup(bracket: 1, games: 200, wins: 88),
            BracketMatchup(bracket: 2, games: 200, wins: 52),
            BracketMatchup(bracket: 3, games: 200, wins: 30)
        ],
        typicalFinishTurn: 9, unfinished: 12, comboWins: 0, playsLike: 2
    )
}

#Preview("Bracket") {
    ScrollView {
        DeckBracketPanel(deck: Library.sample.decks[0], precomputed: .preview)
            .padding()
    }
    .kartickyScreenBackground()
}
#endif
