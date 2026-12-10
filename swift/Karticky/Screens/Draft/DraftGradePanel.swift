import KartickyCore
import KartickyUI
import SwiftUI

/// Hodnocení balíčku z draftu: školní známka, síla, pořadí u stolu, křivka many,
/// co je dobře a co zlepšit. Přepočítá se při každé změně balíčku.
struct DraftGradePanel: View {
    let grade: DraftGrade

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) { mark; headline }
                VStack(alignment: .leading, spacing: 10) { mark; headline }
            }
            curve
            if !grade.strengths.isEmpty || !grade.tips.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(grade.strengths, id: \.self) { line in
                        row(line, systemImage: "checkmark.circle.fill", tint: .kartickyPositive)
                    }
                    ForEach(grade.tips, id: \.self) { line in
                        row(line, systemImage: "exclamationmark.triangle.fill", tint: .kartickyWarning)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gildedPanel(double: true)
    }

    /// Známka jako razítko: velké číslo v Cinzelu ve zlatém kruhu.
    private var mark: some View {
        Text(verbatim: "\(grade.grade)")
            .font(.cinzel(40, relativeTo: .largeTitle))
            .foregroundStyle(grade.grade <= 2 ? Color.kartickyPrice : grade.grade == 3 ? Color.kartickyHeading : Color.kartickyWarning)
            .frame(width: 72, height: 72)
            .background(Circle().fill(Color.kartickyChip))
            .overlay(Circle().strokeBorder(Color.kartickyAccent, lineWidth: 2))
            .accessibilityLabel(Text("Známka \(grade.grade)"))
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: grade.gradeName.capitalized)
                .font(.cinzel(22, relativeTo: .title2))
                // „Nedostatečně“ se při velkém písmu nesmí zlomit uprostřed slova.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(Color.kartickyHeading)
            Text("Síla balíčku \(grade.power) ze 100")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.kartickyLore)
                .monospacedDigit()
            if let rank = grade.rank {
                Text("\(rank). nejsilnější balíček u stolu z 8")
                    .font(.subheadline)
                    .foregroundStyle(rank <= 3 ? Color.kartickyPositive : Color.kartickyMuted)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Křivka many: zlaté sloupce 1, 2, 3, 4, 5, 6+.
    private var curve: some View {
        let peak = max(1, grade.curve.max() ?? 1)
        let labels = ["1", "2", "3", "4", "5", "6+"]
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(grade.curve.enumerated()), id: \.offset) { index, count in
                VStack(spacing: 4) {
                    Text(verbatim: "\(count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.kartickyMuted)
                        .monospacedDigit()
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0xEBC57E), Color(hex: 0xB9873C)], startPoint: .top, endPoint: .bottom))
                        .frame(height: max(3, 56 * CGFloat(count) / CGFloat(peak)))
                    Text(verbatim: labels[index])
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.kartickyLore)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 96, alignment: .bottom)
        .accessibilityElement()
        .accessibilityLabel(Text("Křivka many"))
        .accessibilityValue(Text(verbatim: zip(labels, grade.curve).map { "\($0): \($1)" }.joined(separator: ", ")))
    }

    private func row(_ text: String, systemImage: String, tint: Color) -> some View {
        Label {
            Text(verbatim: text).foregroundStyle(Color.kartickyHeading)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(tint)
        }
        .font(.subheadline)
    }
}

/// Rozbor výběrů: kde by bot na tvém místě vzal jinou kartu (nejvýš pět největších rozdílů).
struct DraftPickReview: View {
    let draft: Draft

    var body: some View {
        let missed = draft.missedPicks()
        VStack(alignment: .leading, spacing: 10) {
            Text("Stejně jako bot jsi vybral \(Int((draft.adviceAgreement * 100).rounded())) % karet.")
                .font(.subheadline)
                .foregroundStyle(Color.kartickyMuted)
            ForEach(missed, id: \.taken.id) { record in
                HStack(spacing: 12) {
                    pickCard(record.taken.card, caption: Text("Vzal sis"))
                    Image(systemName: "arrow.right")
                        .foregroundStyle(Color.kartickyAccent)
                        .accessibilityHidden(true)
                    pickCard(record.suggested.card, caption: Text("Bot by vzal"))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Booster \(record.round + 1), výběr \(record.pick + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.kartickyLore)
                        Text(verbatim: record.suggested.card.printedName ?? record.suggested.card.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.kartickyHeading)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .gildedPanel(cornerRadius: 14)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func pickCard(_ card: CardPrinting, caption: Text) -> some View {
        VStack(spacing: 4) {
            ZoomableCardImage(card: card, width: 54)
            caption.font(.caption2).foregroundStyle(Color.kartickyMuted).lineLimit(1).fixedSize()
        }
    }
}
