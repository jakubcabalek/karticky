/// Několik naposledy uložených hodnot podle klíče; nejstarší se zahodí, ať paměť neroste s každou
/// otevřenou kartou.
public struct RecentValues<Value> {
    private let limit: Int
    private var values: [String: Value] = [:]
    /// Klíče od nejstaršího.
    private var order: [String] = []

    public init(limit: Int) { self.limit = max(1, limit) }

    public subscript(key: String) -> Value? {
        get { values[key] }
        set {
            order.removeAll { $0 == key }
            values[key] = newValue
            guard newValue != nil else { return }
            order.append(key)
            if order.count > limit { values[order.removeFirst()] = nil }
        }
    }
}

extension RecentValues: Sendable where Value: Sendable {}
