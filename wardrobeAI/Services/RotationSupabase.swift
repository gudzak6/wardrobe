import Foundation
import Supabase

enum RotationSupabase {
    static let client: SupabaseClient? = makeClient()

    static var isConfigured: Bool { client != nil }

    private static func makeClient() -> SupabaseClient? {
        guard
            let url = locate(),
            let data = try? Data(contentsOf: url),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let urlString = string(plist["SUPABASE_URL"]),
            let key = string(plist["SUPABASE_PUBLISHABLE_KEY"]),
            let projectURL = URL(string: urlString)
        else { return nil }

        return SupabaseClient(
            supabaseURL: projectURL,
            supabaseKey: key,
            options: SupabaseClientOptions(
                auth: .init(emitLocalSessionAsInitialSession: true)
            )
        )
    }

    private static func locate() -> URL? {
        let candidates = ["Resources", nil as String?]
        for directory in candidates {
            if let directory, let url = Bundle.main.url(forResource: "Supabase", withExtension: "plist", subdirectory: directory) {
                return url
            }
            if directory == nil, let url = Bundle.main.url(forResource: "Supabase", withExtension: "plist") {
                return url
            }
        }
        return nil
    }

    private static func string(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.contains("YOUR_") { return nil }
        return trimmed
    }
}
