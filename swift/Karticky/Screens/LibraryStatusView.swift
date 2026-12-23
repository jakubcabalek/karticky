import KartickyUI
import SwiftUI

/// Než se načte uložená knihovna: točítko, nebo vysvětlení, když ji telefon zrovna nejde přečíst.
/// Dřív Sbírka i Balíčky v té chvíli tvrdily, že jsou prázdné.
struct LibraryStatusView: View {
    let failed: Bool
    let retry: () async -> Void

    var body: some View {
        Group {
            if failed {
                ContentUnavailableView {
                    Label("Data teď nejdou přečíst", systemImage: "lock.iphone")
                } description: {
                    Text("Karty i balíčky zůstaly uložené v telefonu, nic se nesmazalo. Zkusíme to znovu, až se do aplikace vrátíš.")
                } actions: {
                    Button("Zkusit znovu") { Task { await retry() } }.buttonStyle(.gold)
                }
                .foregroundStyle(Color.kartickyLore)
            } else {
                ProgressView("Načítám…").foregroundStyle(Color.kartickyLore)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }
}
