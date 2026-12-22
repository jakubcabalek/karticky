import SwiftUI

/// Skoky mezi záložkami z kterékoli obrazovky: otevřít balíček, hledat kartu, spustit skener.
/// Nastavuje je `RootView`; v náhledech a testech nedělají nic.
struct AppLinks: Sendable {
    var openDeck: @MainActor @Sendable (String) -> Void = { _ in }
    var search: @MainActor @Sendable () -> Void = {}
    var scan: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    @Entry var appLinks = AppLinks()
    /// Zvýší se, když uživatel ťukne na záložku, na které už je: obrazovka se vrátí na začátek.
    @Entry var tabReselected = 0
}
