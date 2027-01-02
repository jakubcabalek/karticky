import KartickyUI
import SwiftUI

/// Datum a čas jako dvě kapsle; ťuknutí otevře kalendář nebo kolečka.
/// Vypadá jako systémový `DatePicker`. Ten si ale drží šířku podle dneška a nejde ho rozšířit:
/// 1. 1. se do něj „9. 12. 2026“ nevešlo a datum se useklo. Tady má kapsle šířku podle svého textu.
struct DateTimeField: View {
    @Binding var date: Date
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @State private var picking: Part?

    private enum Part { case day, time }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            capsule(.day, name: "Datum", text: date.formatted(style.day().month(.defaultDigits).year()))
            capsule(.time, name: "Čas", text: date.formatted(style.hour().minute()))
        }
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, timeZone: timeZone) }

    private func capsule(_ part: Part, name: LocalizedStringKey, text: String) -> some View {
        Button { picking = part } label: {
            // Číslice času jsou stejně široké, jako v systémovém výběru.
            (part == .time ? Text(verbatim: text).monospacedDigit() : Text(verbatim: text))
                .foregroundStyle(picking == part ? Color.kartickyAccent : Color.primary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(minHeight: 36)
                .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                .contentShape(Capsule())
        }
        // V řádku seznamu by jinak ťuknutí kamkoli spustilo obě tlačítka.
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(verbatim: text))
        .popover(isPresented: Binding(get: { picking == part }, set: { if !$0 { picking = nil } }),
                 arrowEdge: .top) {
            picker(part).presentationCompactAdaptation(.popover)
        }
    }

    @ViewBuilder private func picker(_ part: Part) -> some View {
        switch part {
        case .day:
            DatePicker("Datum", selection: $date, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .frame(width: 320)
                .padding(12)
        case .time:
            DatePicker("Čas", selection: $date, in: ...Date(), displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .padding(12)
        }
    }
}
