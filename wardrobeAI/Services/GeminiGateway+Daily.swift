import Auth
import Foundation
import Functions
import Supabase

/// Lets the first of two MainActor tasks win a single continuation.
private final class Once: @unchecked Sendable {
    private var claimed = false
    func claim() -> Bool {
        if claimed { return false }
        claimed = true
        return true
    }
}

extension GeminiGateway {
    struct DailyPiece: Codable, Hashable {
        var itemId: String
        var role: String?
    }

    struct DailyPayload: Decodable {
        var intent: String?
        var name: String?
        var occasion: String?
        var styleTags: [String]?
        var pieces: [DailyPiece]
        var explanation: String?
        var palette: [String]?
        var layering: String?
        var weatherSuitability: String?
        var missingCategories: [String]?
    }

    struct DailyEnvelope: Decodable {
        var model: String?
        var outfits: [DailyPayload]
    }

    struct DailyRefinement: Encodable {
        var intent: String
        var instruction: String
        var current: [DailyPiece]
        var keepIDs: [String]
        var avoidIDs: [String]
        var otherLookIDs: [String]
    }

    /// One request for all requested intents. Returns nil when the service is unreachable or the user is not signed in.
    static func dailyLooks(
        items: [ClothingItem],
        occasion: Occasion,
        weather: WeatherContext,
        profile: UserProfile,
        history: PersonalizationPayload,
        intents: [StylingIntent],
        refinement: DailyRefinement? = nil,
        excludedIDs: Set<UUID> = []
    ) async -> DailyEnvelope? {
        let active = items.filter { $0.status == .active && !excludedIDs.contains($0.id) }
        guard active.count >= 2, let client = RotationSupabase.client else { return nil }
        let payload = DailyRequest(
            items: active.map { DailyItemPayload($0, history: history) },
            occasion: occasion.title,
            weather: WeatherPayload(weather),
            preferences: PreferencePayload(
                aesthetics: profile.aesthetics,
                preferredColors: profile.preferredColors,
                preferredOccasions: profile.preferredOccasions
            ),
            history: history.trimmed(),
            intents: intents.map(\.rawValue),
            refine: refinement,
            excludedIDs: excludedIDs.map(\.uuidString)
        )
        return await first(within: .seconds(40)) {
            guard await hasSession(client) else { return nil }
            do {
                return try await client.functions.invoke(
                    "generate-outfits",
                    options: FunctionInvokeOptions(body: payload, timeoutInterval: 40)
                )
            } catch {
                return nil
            }
        }
    }

    struct ScheduledDailyEnvelope: Decodable {
        var source: String?
        var model: String?
        var outfits: [DailyPayload]?
        var skipped: String?
        var reused: Bool?
    }

    /// Asks the server for today's stored edit, or to generate one. The caller already has a fallback on screen.
    static func scheduledDaily(
        occasion: Occasion,
        weather: WeatherContext,
        profile: UserProfile,
        history: PersonalizationPayload,
        intents: [StylingIntent],
        force: Bool
    ) async -> ScheduledDailyEnvelope? {
        guard let client = RotationSupabase.client else { return nil }
        let payload = ScheduledDailyRequest(
            occasion: occasion.title,
            weather: WeatherPayload(weather),
            preferences: PreferencePayload(
                aesthetics: profile.aesthetics,
                preferredColors: profile.preferredColors,
                preferredOccasions: profile.preferredOccasions
            ),
            history: history.trimmed(),
            intents: intents.map(\.rawValue),
            timezone: TimeZone.current.identifier,
            force: force
        )
        return await first(within: .seconds(40)) {
            guard await hasSession(client) else { return nil }
            do {
                return try await client.functions.invoke(
                    "schedule-daily",
                    options: FunctionInvokeOptions(body: payload, timeoutInterval: 40)
                )
            } catch {
                return nil
            }
        }
    }

    struct AnchorPiece: Codable, Hashable {
        var itemId: String
        var role: String?
        var pairing: String?
    }

    struct AnchorPayload: Decodable {
        var rank: String?
        var name: String?
        var occasion: String?
        var style: String?
        var styleTags: [String]?
        var pieces: [AnchorPiece]
        var whyItWorks: String?
        var palette: [String]?
        var layering: String?
        var tips: [String]?
        var missingCategories: [String]?
    }

    struct AnchorAnalysisPayload: Decodable {
        var summary: String?
        var statement: String?
        var colorStrategy: String?
        var aesthetic: [String]?
    }

    struct AnchorEnvelope: Decodable {
        var model: String?
        var anchorId: String?
        var analysis: AnchorAnalysisPayload?
        var outfits: [AnchorPayload]
        var limitation: String?
    }

    struct AnchorRefinement: Encodable {
        var rank: String
        var instruction: String
        var current: [DailyPiece]
        var keepIDs: [String]
        var avoidIDs: [String]
        var otherLookIDs: [String]
    }

    /// All three anchor looks in one request, using structured metadata only (no images).
    static func anchorLooks(
        items: [ClothingItem],
        anchorID: UUID,
        preference: StylePreference,
        instruction: String,
        weather: WeatherContext,
        profile: UserProfile,
        history: PersonalizationPayload,
        refinement: AnchorRefinement? = nil
    ) async -> AnchorEnvelope? {
        let active = items.filter { $0.status == .active }
        guard active.count >= 2, active.contains(where: { $0.id == anchorID }),
              let client = RotationSupabase.client else { return nil }
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = AnchorRequest(
            anchorId: anchorID.uuidString,
            items: active.map { DailyItemPayload($0, history: history) },
            preference: preference.rawValue,
            instruction: trimmed.isEmpty ? nil : String(trimmed.prefix(300)),
            occasion: preference.occasion?.title,
            weather: WeatherPayload(weather),
            preferences: PreferencePayload(
                aesthetics: profile.aesthetics,
                preferredColors: profile.preferredColors,
                preferredOccasions: profile.preferredOccasions
            ),
            history: history.trimmed(),
            anchorRefine: refinement
        )
        return await first(within: .seconds(12)) {
            guard await hasSession(client) else { return nil }
            do {
                return try await client.functions.invoke(
                    "generate-outfits",
                    options: FunctionInvokeOptions(body: payload)
                )
            } catch {
                return nil
            }
        }
    }

    /// Returns the first result, so a stalled Gemini call cannot leave the screen spinning.
    private static func first<T>(
        within duration: Duration,
        operation: @escaping @MainActor () async -> T?
    ) async -> T? {
        let gate = Once()
        return await withCheckedContinuation { continuation in
            Task { @MainActor in
                let value = await operation()
                if gate.claim() { continuation.resume(returning: value) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: duration)
                if gate.claim() { continuation.resume(returning: nil) }
            }
        }
    }

    static func currentUserID() async -> String? {
        guard let client = RotationSupabase.client else { return nil }
        return try? await client.auth.session.user.id.uuidString
    }
}

struct PersonalizationPayload: Encodable, Hashable {
    struct LookSummary: Encodable, Hashable {
        var name: String
        var itemIds: [String]
    }

    struct WornSummary: Encodable, Hashable {
        var daysAgo: Int
        var itemIds: [String]
    }

    var liked: [LookSummary] = []
    var disliked: [LookSummary] = []
    var saved: [LookSummary] = []
    var favorites: [LookSummary] = []
    var recentlyWorn: [WornSummary] = []
    var replacedItemIds: [String] = []
    var frequentColors: [String] = []
    var preferredStyles: [String] = []
    var recentlyAddedIds: [String] = []
    var underusedIds: [String] = []
    var previousSuggestions: [LookSummary] = []
}

private struct ScheduledDailyRequest: Encodable {
    var occasion: String
    var weather: WeatherPayload
    var preferences: PreferencePayload
    var history: PersonalizationPayload
    var intents: [String]
    var timezone: String
    var force: Bool
}

private struct DailyRequest: Encodable {
    var mode = "daily"
    var items: [DailyItemPayload]
    var occasion: String
    var weather: WeatherPayload
    var preferences: PreferencePayload
    var history: PersonalizationPayload
    var intents: [String]
    var refine: GeminiGateway.DailyRefinement?
    var excludedIDs: [String]
}

private struct AnchorRequest: Encodable {
    var mode = "anchor"
    var anchorId: String
    var items: [DailyItemPayload]
    var preference: String
    var instruction: String?
    var occasion: String?
    var weather: WeatherPayload
    var preferences: PreferencePayload
    var history: PersonalizationPayload
    var anchorRefine: GeminiGateway.AnchorRefinement?
}

private struct PreferencePayload: Encodable {
    var aesthetics: [String]
    var preferredColors: [String]
    var preferredOccasions: [String]
}

private struct WeatherPayload: Encodable {
    var source: String
    var band: String
    var season: String
    var temperatureC: Int?
    var feelsLikeC: Int?
    var highC: Int?
    var lowC: Int?
    var precipitationChance: Int?
    var windKph: Int?
    var condition: String?
    var fresh: Bool

    init(_ weather: WeatherContext) {
        source = weather.isManual ? "user-selected" : "forecast"
        band = weather.band.rawValue
        season = weather.season.rawValue
        temperatureC = weather.temperatureC.map { Int($0.rounded()) }
        feelsLikeC = weather.feelsLikeC.map { Int($0.rounded()) }
        highC = weather.highC.map { Int($0.rounded()) }
        lowC = weather.lowC.map { Int($0.rounded()) }
        precipitationChance = weather.precipitationChance.map { Int(($0 * 100).rounded()) }
        windKph = weather.windKph.map { Int($0.rounded()) }
        condition = weather.condition
        fresh = weather.reflectsLiveForecast
    }
}

private struct DailyItemPayload: Encodable {
    var id: String
    var name: String
    var category: String
    var subcategory: String?
    var primaryColor: String?
    var secondaryColors: [String]
    var pattern: String?
    var material: String?
    var texture: String?
    var fit: String?
    var silhouette: String?
    var layeringRole: String?
    var formality: String?
    var seasons: [String]
    var warmth: String?
    var style: [String]
    var compatibleColors: [String]

    init(_ item: ClothingItem, history: PersonalizationPayload) {
        _ = history
        id = item.id.uuidString
        name = item.name
        category = item.category.rawValue
        subcategory = item.subcategory.rawValue
        primaryColor = item.primaryColor
        secondaryColors = item.secondaryColors
        pattern = item.pattern
        material = item.material
        texture = item.texture
        fit = item.fit
        silhouette = item.silhouette
        layeringRole = item.layeringRole
        formality = item.formality?.rawValue
        seasons = item.seasons.map(\.rawValue)
        warmth = item.warmth?.rawValue
        style = item.styleTags
        compatibleColors = item.compatibleColors
    }
}

private extension PersonalizationPayload {
    func trimmed() -> PersonalizationPayload {
        var copy = self
        copy.liked = Array(liked.prefix(4))
        copy.disliked = Array(disliked.prefix(4))
        copy.saved = Array(saved.prefix(4))
        copy.favorites = Array(favorites.prefix(4))
        copy.recentlyWorn = Array(recentlyWorn.prefix(6))
        copy.previousSuggestions = Array(previousSuggestions.prefix(3))
        copy.frequentColors = Array(frequentColors.prefix(6))
        copy.preferredStyles = Array(preferredStyles.prefix(6))
        copy.recentlyAddedIds = Array(recentlyAddedIds.prefix(6))
        copy.underusedIds = Array(underusedIds.prefix(6))
        copy.replacedItemIds = Array(replacedItemIds.prefix(8))
        return copy
    }
}
