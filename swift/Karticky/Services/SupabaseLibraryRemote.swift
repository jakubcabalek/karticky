import Foundation
import KartickyCore
import Supabase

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
