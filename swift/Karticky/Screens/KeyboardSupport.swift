import KartickyUI
import SwiftUI
import UIKit

// Klávesnice v celé aplikaci stejně: obsah pod polem jde potáhnout dolů a klávesnice
// s ním zajede, nad klávesnicí je vždy „Hotovo“ (číselná klávesnice Return nemá,
// u víceřádkového textu Return dělá nový řádek).

extension View {
    /// Tlačítko „Hotovo“ nad klávesnicí, které ji schová. Dává se jednou na obrazovku
    /// (na `Form`, `List` nebo `ScrollView`), ne na každé pole: víc stejných položek
    /// `.keyboard` v jedné obrazovce SwiftUI zobrazí vedle sebe.
    func kartickyKeyboardDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Hotovo") { dismissKeyboard() }
                    .fontWeight(.semibold)
            }
        }
    }

    /// Obrazovka s poli: klávesnice zajede potažením obsahu dolů a nad ní je „Hotovo“.
    func kartickyDismissesKeyboard() -> some View {
        scrollDismissesKeyboard(.interactively)
            .kartickyKeyboardDone()
    }
}

extension View {
    /// Pole hledání na obrazovce bez navigační lišty (Hledat, Sbírka): tam se položky `.keyboard`
    /// nezobrazí, takže „Hotovo“ je vedle pole jako „Zrušit“ u systémového hledání, jen když se píše.
    func searchFieldDone(focused: FocusState<Bool>.Binding) -> some View {
        modifier(SearchFieldDone(focused: focused))
    }
}

private struct SearchFieldDone: ViewModifier {
    var focused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        HStack(spacing: 12) {
            content
            if focused.wrappedValue {
                Button("Hotovo") { focused.wrappedValue = false }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.kartickyAccent)
                    .frame(minHeight: 44)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: focused.wrappedValue)
    }
}

/// Schová klávesnici, ať je otevřená z kteréhokoli pole.
@MainActor func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// Je teď vidět softwarová klávesnice? Spodní lišta aplikace se pod ní schová,
/// jinak by vyjela nad klávesnici a zakryla výsledky hledání.
struct KeyboardVisibility: ViewModifier {
    @Binding var visible: Bool

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                // Hardwarová klávesnice hlásí jen lištu s návrhy (výška pod ~100 pt), tu nepočítáme.
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                let shown = (frame?.height ?? 0) > 100
                if shown != visible { withAnimation(.easeOut(duration: 0.15)) { visible = shown } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if visible { withAnimation(.easeOut(duration: 0.15)) { visible = false } }
            }
    }
}

extension View {
    func trackingKeyboard(_ visible: Binding<Bool>) -> some View {
        modifier(KeyboardVisibility(visible: visible))
    }
}
