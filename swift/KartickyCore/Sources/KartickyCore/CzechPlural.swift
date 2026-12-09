import Foundation

/// Tvar českého slova podle počtu: 1 „karta“, 2–4 „karty“, jinak „karet“ (i pro nulu).
/// Záporné číslo se bere tak, jak je (tedy „karet“); kdo má znaménko zvlášť, pošle absolutní hodnotu.
public func czechPlural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
    switch count {
    case 1: one
    case 2...4: few
    default: many
    }
}
