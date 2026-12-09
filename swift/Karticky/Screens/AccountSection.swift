import AuthenticationServices
import KartickyCore
import KartickyUI
import SwiftUI

/// Účet v Nastavení: přihlášení přes Apple nebo odkazem z e-mailu, stav synchronizace, odhlášení.
/// Bez nastaveného Supabase (`Secrets.xcconfig`) se nezobrazí.
struct AccountSection: View {
    @Environment(AccountModel.self) private var account: AccountModel?
    @Environment(\.colorScheme) private var colorScheme
    @State private var email = ""
    @State private var linkSentTo: String?
    @State private var isSending = false

    var body: some View {
        if let account, account.isAvailable {
            if account.isSignedIn {
                signedIn(account)
            } else {
                signedOut(account)
            }
        }
    }

    private func signedIn(_ account: AccountModel) -> some View {
        Section {
            LabeledContent("Přihlášen", value: account.email ?? String(localized: "Apple ID"))
            LabeledContent("Synchronizace") {
                Text(verbatim: statusText(account)).foregroundStyle(account.syncState == .error ? Color.orange : .secondary)
            }
            Button("Synchronizovat teď") { Task { await account.pull() } }
                .disabled(account.syncState == .syncing)
            Button("Odhlásit", role: .destructive) { Task { await account.signOut() } }
        } header: {
            Text("Účet")
        } footer: {
            Text("Sbírka, Chci a balíčky jsou stejné na všech zařízeních s tímhle účtem. Po odhlášení zůstanou i v telefonu.")
        }
        .listRowBackground(Color.kartickyChip)
    }

    private func signedOut(_ account: AccountModel) -> some View {
        Section {
            SignInWithAppleButton(.signIn) { request in
                account.prepareAppleRequest(request)
            } onCompletion: { result in
                Task { await account.finishApple(result) }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(minHeight: 44)

            if let linkSentTo {
                Text("Odkaz je na cestě na \(linkSentTo). Otevři ho v tomhle telefonu.")
                    .font(.footnote)
            } else {
                TextField("E-mail", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit(sendLink)
                Button("Poslat odkaz pro přihlášení", action: sendLink)
                    .disabled(email.isEmpty || isSending)
            }
            if let error = account.errorText {
                Text(verbatim: error).font(.footnote).foregroundStyle(Color.orange)
            }
        } header: {
            Text("Účet")
        } footer: {
            Text("S účtem máš sbírku, Chci a balíčky stejné na všech zařízeních. Bez účtu zůstává všechno jen v telefonu.")
        }
        .listRowBackground(Color.kartickyChip)
    }

    private func sendLink() {
        guard let account, !email.isEmpty else { return }
        isSending = true
        Task {
            if await account.sendMagicLink(to: email) { linkSentTo = email }
            isSending = false
        }
    }

    private func statusText(_ account: AccountModel) -> String {
        switch account.syncState {
        case .syncing: String(localized: "Synchronizuji…")
        case .error: String(localized: "Nepovedlo se, zkus to znovu")
        case .off: String(localized: "Vypnutá")
        case .synced:
            if let date = account.lastSyncedAt {
                String(localized: "Hotovo \(date.formatted(date: .omitted, time: .shortened))")
            } else {
                String(localized: "Hotovo")
            }
        }
    }
}
