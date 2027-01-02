import Foundation

/// The server's on/off switches. A key that is missing is off.
protocol FeatureFlagSource: Sendable {
    func fetch() async throws -> [String: Bool]
}

/// Reads the `feature_flags` table with the public key: guests need the flags too, and the table is only
/// promised to be readable with that key, so a signed-in person's token is never sent.
struct SupabaseFeatureFlags: FeatureFlagSource {
    private struct Row: Decodable {
        let key: String
        let enabled: Bool
    }

    let supabaseURL: URL
    let anonKey: String
    var session: URLSession = .shared

    func fetch() async throws -> [String: Bool] {
        var request = URLRequest(url: supabaseURL
            .appending(path: "rest/v1/feature_flags")
            .appending(queryItems: [URLQueryItem(name: "select", value: "key,enabled")]))
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let rows = try JSONDecoder().decode([Row].self, from: data)
        return Dictionary(rows.map { ($0.key, $0.enabled) }, uniquingKeysWith: { first, _ in first })
    }
}

/// For Dev, whose local database has no `feature_flags` table, and for sample data.
struct FixedFeatureFlags: FeatureFlagSource {
    let flags: [String: Bool]

    func fetch() async throws -> [String: Bool] { flags }
}
