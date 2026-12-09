import BackgroundTasks
import Foundation
import KartickyCore
import KartickyUI
import UserNotifications

/// Upozornění „Zlevnilo“ pro karty ze seznamu Chci. O povolení se aplikace ptá až ve chvíli,
/// kdy si uživatel nastaví první cílovou cenu (dřív by to nedávalo smysl).
enum PriceNotifications {
    static func requestPermission() async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func post(_ alerts: [PriceAlert], rates: ExchangeRates?) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        // Koruny jen se zapnutým přepočtem v Nastavení, jinak eura (cílová cena je z Cardmarketu).
        let display = PriceDisplay(currency: .eur, czkRates: PriceSettings.inCzk ? rates ?? .fallback : nil)
        for alert in alerts.prefix(5) {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Zlevnilo: \(alert.entry.card.name)")
            let price = display.format(alert.price)
            let target = alert.entry.targetPrice.map(display.format) ?? ""
            content.body = String(localized: "Teď stojí \(price), tvůj cíl je \(target).")
            content.sound = .default
            content.threadIdentifier = "chci"
            let request = UNNotificationRequest(identifier: "chci-\(alert.entry.key)", content: content, trigger: nil)
            try? await center.add(request)
        }
        if alerts.count > 5 {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Zlevnilo víc karet ze seznamu Chci")
            content.body = String(localized: "Celkem \(alerts.count) karet je za cílovou cenu nebo levněji.")
            content.threadIdentifier = "chci"
            try? await center.add(UNNotificationRequest(identifier: "chci-souhrn", content: content, trigger: nil))
        }
    }
}

/// Obnova cen na pozadí jednou denně (iOS si sám vybere vhodnou chvíli, typicky přes noc u nabíječky).
/// Identifikátor je v Config/Cloud.plist (`BGTaskSchedulerPermittedIdentifiers`).
enum PriceBackgroundRefresh {
    static let identifier = "com.jakubcabalek.karticky.prices"

    /// Naplánuje další obnovu nejdřív na zítřek ráno; volá se při odchodu aplikace do pozadí.
    static func schedule(now: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Prague") ?? .current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        request.earliestBeginDate = calendar.date(byAdding: .hour, value: 7, to: tomorrow)
        try? BGTaskScheduler.shared.submit(request)
    }
}
