import AuthenticationServices
import CryptoKit
import Foundation
import KartickyCore
import Observation
import Supabase

// Účet a synchronizace (jako cloud.ts a App.tsx): přihlášení přes Apple nebo odkazem z e-mailu,
// jedna knihovna na účet v tabulce `library_data`. Účty jsou volitelné; bez adresy a klíče Supabase
// v `Secrets.xcconfig` jsou skryté a všechno běží jen v telefonu.

/// Adresa projektu Supabase a publishable klíč z Info.plist (`Config/Cloud.plist` ← `Secrets.xcconfig`).
struct CloudConfig: Equatable {
    var url: URL
    var key: String

    static let redirect = URL(string: "karticky://auth-callback")

    static func fromBundle(_ bundle: Bundle = .main) -> CloudConfig? {
        from(url: bundle.object(forInfoDictionaryKey: "SupabaseURL") as? String,
             key: bundle.object(forInfoDictionaryKey: "SupabasePublishableKey") as? String)
    }

    /// Prázdná hodnota nebo nenahrazená proměnná (`$(SUPABASE_URL)`) = účty vypnuté.
    static func from(url: String?, key: String?) -> CloudConfig? {
        let url = url?.trimmingCharacters(in: .whitespaces) ?? ""
        let key = key?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !url.isEmpty, !key.isEmpty, !url.contains("$("), !key.contains("$("),
              let parsed = URL(string: url), parsed.scheme == "https" else { return nil }
        return CloudConfig(url: parsed, key: key)
    }
}

/// Řádek `library_data` přes PostgREST.
struct SupabaseLibraryRemote: CloudLibraryRemote {
    let client: SupabaseClient
    let userId: String

    private struct Row: Codable {
        var data: Library
        var revision: Int
    }

    private struct NewRow: Encodable {
        var user_id: String // swiftlint:disable:this identifier_name
        var data: Library
        var revision: Int
    }

    private struct Change: Encodable {
        var data: Library
        var revision: Int
        var updated_at: String // swiftlint:disable:this identifier_name
    }

    func read() async throws -> CloudLibrary? {
        let rows: [Row] = try await client.from("library_data").select("data, revision")
            .eq("user_id", value: userId).limit(1).execute().value
        return rows.first.map { CloudLibrary(library: $0.data, revision: $0.revision) }
    }

    func write(_ library: Library, expectedRevision: Int?) async throws -> CloudWriteResult {
        guard let expectedRevision else {
            do {
                let rows: [Row] = try await client.from("library_data")
                    .insert(NewRow(user_id: userId, data: library, revision: 1), returning: .representation)
                    .select("data, revision").execute().value
                if let row = rows.first { return .saved(CloudLibrary(library: row.data, revision: row.revision)) }
            } catch let error as PostgrestError where error.code == "23505" {
                // Řádek mezitím založilo jiné zařízení.
            }
            return .conflict(try await read())
        }
        let change = Change(
            data: library, revision: expectedRevision + 1,
            updated_at: Date().formatted(.iso8601)
        )
        let rows: [Row] = try await client.from("library_data")
            .update(change, returning: .representation)
            .eq("user_id", value: userId).eq("revision", value: expectedRevision)
            .select("data, revision").execute().value
        if let row = rows.first { return .saved(CloudLibrary(library: row.data, revision: row.revision)) }
        return .conflict(try await read())
    }
}

/// Přihlášený účet a synchronizace knihovny: načtení a spojení při přihlášení a návratu do aplikace,
/// zápis 1,5 s po poslední změně.
@MainActor @Observable
final class AccountModel {
    private(set) var email: String?
    private(set) var isSignedIn = false
    private(set) var syncState: CloudSyncState = .off
    private(set) var lastSyncedAt: Date?
    var errorText: String?

    let isAvailable: Bool
    @ObservationIgnored private let client: SupabaseClient?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var sync: LibrarySync?
    @ObservationIgnored private var userId: String?
    @ObservationIgnored private var pendingPush: Task<Void, Never>?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var appleNonce: String?
    /// Poslední rozběhnuté kolo synchronizace; další počká, ať se dvě nepřekrývají.
    @ObservationIgnored private var lastRound: Task<Void, Never>?
    @ObservationIgnored var pushDelay: Duration = .milliseconds(1500)

    init(config: CloudConfig?) {
        isAvailable = config != nil
        client = config.map {
            SupabaseClient(
                supabaseURL: $0.url, supabaseKey: $0.key,
                options: SupabaseClientOptions(auth: .init(redirectToURL: CloudConfig.redirect, emitLocalSessionAsInitialSession: true))
            )
        }
    }

    static func live() -> AccountModel {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-KartickySampleLibrary") { return AccountModel(config: nil) }
        #endif
        return AccountModel(config: CloudConfig.fromBundle())
    }

    /// Začne sledovat přihlášení. Knihovna musí být načtená (`AppModel.load`), jinak by se do účtu
    /// poslala prázdná.
    func start(_ model: AppModel) {
        guard let client, listening == nil else { return }
        self.model = model
        listening = Task { [weak self] in
            for await (_, session) in client.auth.authStateChanges {
                await self?.sessionChanged(session)
            }
        }
    }

    private func sessionChanged(_ session: Session?) async {
        // Prošlá relace se obnoví sama; do té doby se nesynchronizuje.
        let user = session.flatMap { $0.isExpired ? nil : $0.user }
        email = user?.email
        isSignedIn = user != nil
        let id = user?.id.uuidString.lowercased()
        guard id != userId else { return }
        userId = id
        pendingPush?.cancel()
        guard let client, let id else {
            sync = nil
            syncState = .off
            return
        }
        sync = LibrarySync(remote: SupabaseLibraryRemote(client: client, userId: id))
        await pull()
    }

    // MARK: - Synchronizace

    /// Načte účet a spojí ho s telefonem (přihlášení, návrat do aplikace, „Synchronizovat teď“).
    func pull() async {
        await round { sync, library in try await sync.pull(library) }
    }

    /// Knihovna se změnila: do účtu odejde 1,5 s po poslední změně.
    func libraryChanged() {
        guard sync != nil else { return }
        pendingPush?.cancel()
        let delay = pushDelay
        pendingPush = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.push()
        }
    }

    private func push() async {
        await round { sync, library in try await sync.push(library) }
    }

    /// Jedno kolo nad aktuální knihovnou, až doběhne předchozí.
    private func round(_ work: @escaping @Sendable (LibrarySync, Library) async throws -> CloudSyncResult) async {
        let previous = lastRound
        let task = Task { [weak self] in
            await previous?.value
            guard let self, let sync = self.sync, let model = self.model else { return }
            await model.load()
            guard model.isLoaded, sync === self.sync else { return }
            self.syncState = .syncing
            do {
                let result = try await work(sync, model.library)
                // Mezitím se uživatel odhlásil nebo přepnul účet: výsledek patří starému účtu.
                guard sync === self.sync else { return }
                self.apply(result)
            } catch {
                if sync === self.sync { self.syncState = .error }
            }
        }
        lastRound = task
        await task.value
    }

    private func apply(_ result: CloudSyncResult) {
        if let merged = result.merged, let model {
            // Mezitím mohl uživatel něco změnit: jeho změny zůstanou (spojení, ne přepsání).
            model.applySynced(mergeLibraries(model.library, merged))
        }
        syncState = result.state
        if result.state == .synced { lastSyncedAt = Date() }
    }

    // MARK: - Přihlášení

    /// Požadavek pro tlačítko „Přihlásit přes Apple“: e-mail a jednorázový nonce (Supabase ho ověří).
    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        appleNonce = nonce
        request.requestedScopes = [.email]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func finishApple(_ result: Result<ASAuthorization, Error>) async {
        errorText = nil
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorText = Self.message(for: error)
        case .success(let authorization):
            guard let client,
                  let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let token = credential.identityToken.flatMap({ String(bytes: $0, encoding: .utf8) }),
                  let nonce = appleNonce else {
                errorText = String(localized: "Přihlášení přes Apple se nepovedlo, zkus to znovu.")
                return
            }
            do {
                _ = try await client.auth.signInWithIdToken(
                    credentials: OpenIDConnectCredentials(provider: .apple, idToken: token, nonce: nonce)
                )
            } catch {
                errorText = Self.message(for: error)
            }
        }
    }

    /// Pošle odkaz pro přihlášení e-mailem. Vrátí true, když odešel.
    func sendMagicLink(to email: String) async -> Bool {
        errorText = nil
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client else { return false }
        guard email.contains("@"), email.contains(".") else {
            errorText = String(localized: "Zadej celý e-mail.")
            return false
        }
        do {
            try await client.auth.signInWithOTP(email: email, redirectTo: CloudConfig.redirect)
            return true
        } catch {
            errorText = Self.message(for: error)
            return false
        }
    }

    /// Odkaz z e-mailu otevřel aplikaci (`karticky://auth-callback?code=…`).
    func handle(_ url: URL) async {
        guard let client, url.scheme == CloudConfig.redirect?.scheme, url.host() == CloudConfig.redirect?.host() else { return }
        do {
            _ = try await client.auth.session(from: url)
        } catch {
            errorText = Self.message(for: error)
        }
    }

    func signOut() async {
        // Poslední změny odejdou do účtu ještě před odhlášením.
        if pendingPush != nil {
            pendingPush?.cancel()
            await push()
        }
        try? await client?.auth.signOut(scope: .local)
    }

    // MARK: - Pomocné

    private static func randomNonce() -> String {
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<32).map { _ in characters[Int.random(in: 0..<characters.count, using: &generator)] })
    }

    /// Česky pro chyby, na které lidé narazí (`authErrorText` v cloud.ts).
    static func message(for error: Error) -> String {
        let text = String(describing: error).lowercased()
        if text.contains("rate limit") || text.contains("over_email_send_rate_limit") {
            return String(localized: "Odkazů odešlo moc najednou. Zkus to za chvíli.")
        }
        if text.contains("provider is not enabled") || text.contains("unsupported provider") {
            return String(localized: "Tohle přihlášení ještě není zapnuté v nastavení účtů.")
        }
        if text.contains("expired") || text.contains("invalid") && text.contains("code") {
            return String(localized: "Odkaz už neplatí. Pošli si nový.")
        }
        if error is URLError || text.contains("network") || text.contains("offline") {
            return String(localized: "Nejde se připojit. Zkontroluj internet.")
        }
        return String(localized: "Něco se pokazilo, zkus to znovu.")
    }
}

#if DEBUG
extension AccountModel {
    /// Účty zapnuté (bez sítě, nikdo přihlášený): náhledy a snapshoty Nastavení.
    static func preview() -> AccountModel {
        AccountModel(config: CloudConfig.from(url: "https://example.supabase.co", key: "sb_publishable_preview"))
    }
}
#endif
