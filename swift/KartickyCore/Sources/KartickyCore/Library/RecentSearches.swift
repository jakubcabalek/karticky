import Foundation

/// Poslední hledání, nejnovější první, bez ohledu na velikost písmen každé jednou.
/// Kratší než dvě písmena se neukládá.
public func rememberSearch(_ recent: [String], _ query: String, limit: Int = 8) -> [String] {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.count >= 2 else { return recent }
    let others = recent.filter { $0.caseInsensitiveCompare(text) != .orderedSame }
    return Array(([text] + others).prefix(limit))
}
