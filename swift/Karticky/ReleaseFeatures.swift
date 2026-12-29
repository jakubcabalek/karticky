/// Co je zapnuté ve vydané verzi. Kód vypnuté funkce i její testy zůstávají.
enum ReleaseFeatures {
    /// Draft proti botům. Ve verzi 1.0 schovaný: Fan Content Policy od Wizards nedovoluje použít karty
    /// v jiných hrách, ani zdarma. Zpátky ho vrátí `true` (a přenahrání snímků `testGameHub*`).
    static let draft = false
}
