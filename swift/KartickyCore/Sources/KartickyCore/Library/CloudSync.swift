import Foundation

// Synchronizace knihovny s účtem (port `push`/`pull` z App.tsx a `readCloudLibrary`/`writeCloudLibrary`
// z cloud.ts). Jeden řádek `library_data` na účet s číslem verze (`revision`): zápis projde jen tehdy,
// když mezitím nikdo jiný nezapsal (`revision = expected`). Jinak se verze z účtu spojí s tou
// z telefonu (`mergeLibraries`) a zkusí se znovu, nejvýš třikrát.
//
// Síť (Supabase) dodává aplikace přes `CloudLibraryRemote`, tady je jen logika, ať jde testovat.

/// Knihovna uložená v účtu a její verze.
public struct CloudLibrary: Equatable, Sendable {
    public var library: Library
    public var revision: Int

    public init(library: Library, revision: Int) {
        self.library = library
        self.revision = revision
    }
}

/// Výsledek zápisu: uloženo, nebo mezitím zapsal někdo jiný (s jeho verzí, když ji jde přečíst).
public enum CloudWriteResult: Equatable, Sendable {
    case saved(CloudLibrary)
    case conflict(CloudLibrary?)
}

/// Řádek `library_data` přihlášeného uživatele.
public protocol CloudLibraryRemote: Sendable {
    /// nil = účet ještě knihovnu nemá.
    func read() async throws -> CloudLibrary?
    /// `expectedRevision` nil = první zápis (insert); jinak update jen při stejné verzi.
    func write(_ library: Library, expectedRevision: Int?) async throws -> CloudWriteResult
}

/// Stav synchronizace pro Nastavení.
public enum CloudSyncState: String, Equatable, Sendable {
    case off, syncing, synced, error
}

/// Výsledek jednoho kola: knihovna, kterou má telefon převzít (spojená s účtem), když se změnila.
public struct CloudSyncResult: Equatable, Sendable {
    public var merged: Library?
    public var state: CloudSyncState

    public init(merged: Library?, state: CloudSyncState) {
        self.merged = merged
        self.state = state
    }
}

/// Synchronizace jednoho přihlášeného účtu. Pamatuje si verzi v účtu a naposledy synchronizovanou
/// knihovnu (stejná knihovna se znovu neposílá).
public actor LibrarySync {
    public static let maxAttempts = 3
    private let remote: CloudLibraryRemote
    private var revision: Int?
    private var lastSynced: Library?

    public init(remote: CloudLibraryRemote) {
        self.remote = remote
    }

    /// Zápis knihovny z telefonu. Při konfliktu se spojí s verzí z účtu a zkusí znovu.
    public func push(_ local: Library) async throws -> CloudSyncResult {
        var current = local
        var merged: Library?
        for _ in 0..<Self.maxAttempts {
            if let lastSynced, lastSynced == current { return CloudSyncResult(merged: merged, state: .synced) }
            switch try await remote.write(current, expectedRevision: revision) {
            case .saved(let saved):
                revision = saved.revision
                lastSynced = current
                return CloudSyncResult(merged: merged, state: .synced)
            case .conflict(let other):
                // Mezitím zapsalo jiné zařízení: jeho verze se spojí s touhle a zkusí se znovu.
                revision = other?.revision
                if let other {
                    current = mergeLibraries(current, other.library)
                    merged = current
                }
            }
        }
        return CloudSyncResult(merged: merged, state: .error)
    }

    /// Načtení z účtu (přihlášení, návrat do aplikace): spojí se s telefonem a výsledek se zapíše zpátky.
    public func pull(_ local: Library) async throws -> CloudSyncResult {
        let remoteLibrary = try await remote.read()
        revision = remoteLibrary?.revision
        var current = local
        var merged: Library?
        if let remoteLibrary {
            current = mergeLibraries(local, remoteLibrary.library)
            lastSynced = remoteLibrary.library
            if current != local { merged = current }
        } else {
            lastSynced = nil
        }
        let pushed = try await push(current)
        return CloudSyncResult(merged: pushed.merged ?? merged, state: pushed.state)
    }
}
