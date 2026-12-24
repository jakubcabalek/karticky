import KartickyUI
import SwiftUI

extension View {
    /// „Vyčistit“ v liště výpočtů u stolu (boj, výhra). Zadaný stůl návrat zpátky nezahodí,
    /// takže se maže jen tady, a protože to nejde vrátit, napřed se zeptá.
    func clearTableButton(isEmpty: Bool, clear: @escaping () -> Void) -> some View {
        modifier(ClearTableButton(isEmpty: isEmpty, clear: clear))
    }
}

private struct ClearTableButton: ViewModifier {
    let isEmpty: Bool
    let clear: () -> Void
    @State private var confirming = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                if !isEmpty {
                    ToolbarItem(placement: .primaryAction) { Button("Vyčistit") { confirming = true } }
                }
            }
            .confirmationDialog("Vyčistit stůl?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Vyčistit stůl", role: .destructive, action: clear)
            } message: {
                Text("Zadané karty a životy zmizí. Sbírky se to netýká.")
            }
    }
}
