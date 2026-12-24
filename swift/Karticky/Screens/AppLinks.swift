import SwiftUI

/// Skoky mezi záložkami z kterékoli obrazovky (otevřít balíček nebo místo ve Sbírce, hledat kartu, spustit
/// skener) a krátké hlášení, co se kam uložilo. Nastavuje je `RootView`; v náhledech a testech nedělají nic.
struct AppLinks: Sendable {
    var openDeck: @MainActor @Sendable (String) -> Void = { _ in }
    /// Sbírka od začátku, nebo rovnou místo v ní (Chci, šanon, karta).
    var openCollection: @MainActor @Sendable (CollectionRoute?) -> Void = { _ in }
    var search: @MainActor @Sendable () -> Void = {}
    var scan: @MainActor @Sendable () -> Void = {}
    /// Ukáže hlášení nad spodní lištou (`AppNotice`), po zavření listu nebo obrazovky přes celý displej.
    var notify: @MainActor @Sendable (AppNotice) -> Void = { _ in }
}

extension EnvironmentValues {
    @Entry var appLinks = AppLinks()
    /// Zvýší se, když uživatel ťukne na záložku, na které už je: obrazovka se vrátí na začátek.
    @Entry var tabReselected = 0
}
