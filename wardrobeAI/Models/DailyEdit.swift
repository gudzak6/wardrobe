import Foundation

enum StylingIntent: String, Codable, CaseIterable, Identifiable, Hashable {
    case reliable, discovery, elevated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reliable: "Best Match"
        case .discovery: "Discover Something New"
        case .elevated: "Alternative Look"
        }
    }

    var brief: String {
        switch self {
        case .reliable: "The strongest combination for this wardrobe, style, and weather."
        case .discovery: "A wearable new way to wear clothes already in the closet."
        case .elevated: "A different direction, silhouette, palette, or formality."
        }
    }
}

enum RecommendationSource: String, Codable, Hashable {
    case gemini, local, mixed

    var label: String {
        switch self {
        case .gemini: "AI Styled"
        case .local: "On-device Styled"
        case .mixed: "AI Styled"
        }
    }
}

enum LookFeedback: String, Codable, Hashable {
    case liked, disliked
}

struct WeatherContext: Codable, Hashable {
    var band: TemperatureFeel
    var season: Season
    var isManual: Bool
    var temperatureC: Double?
    var feelsLikeC: Double?
    var highC: Double?
    var lowC: Double?
    var precipitationChance: Double?
    var windKph: Double?
    var condition: String?

    var hasForecast: Bool { temperatureC != nil }

    /// A live reading, as opposed to a manual band or a seasonal stand-in.
    var reflectsLiveForecast: Bool { hasForecast && !isManual }

    var wantsRainLayer: Bool { (precipitationChance ?? 0) >= 0.4 }

    static func manual(_ band: TemperatureFeel, date: Date = .now) -> WeatherContext {
        WeatherContext(band: band, season: .current(for: date), isManual: true)
    }

    static func unknown(date: Date = .now) -> WeatherContext {
        let season = Season.current(for: date)
        let band: TemperatureFeel = switch season {
        case .winter: .cold
        case .autumn, .spring: .cool
        case .summer: .warm
        }
        return WeatherContext(band: band, season: season, isManual: true)
    }
}

extension Season {
    static func current(for date: Date, southern: Bool = false) -> Season {
        let month = Calendar.current.component(.month, from: date)
        let north: Season = switch month {
        case 3...5: .spring
        case 6...8: .summer
        case 9...11: .autumn
        default: .winter
        }
        guard southern else { return north }
        switch north {
        case .spring: return .autumn
        case .summer: return .winter
        case .autumn: return .spring
        case .winter: return .summer
        }
    }
}

struct DailyLook: Identifiable, Codable, Hashable {
    var id: UUID
    var intent: StylingIntent
    var name: String
    var occasion: Occasion
    var styleTags: [String]
    var pieces: [OutfitPieceRef]
    var explanation: String
    var palette: [String]
    var layering: String?
    var weatherNote: String?
    var missingCategories: [ClothingCategory]
    var source: RecommendationSource
    var feedback: LookFeedback?
    var isSaved = false
    var wornAt: Date?

    var signature: [String] {
        pieces.map { "\($0.role.rawValue):\($0.itemID.uuidString)" }.sorted()
    }

    var itemIDs: [UUID] { pieces.map(\.itemID) }

    var draft: OutfitDraft {
        OutfitDraft(
            id: id,
            name: name,
            occasion: occasion,
            style: styleTags.first.map { $0.capitalized } ?? intent.title,
            explanation: explanation,
            layering: layering,
            adjustments: missingCategories.contains(.shoes) ? "Footwear is not in this wardrobe yet." : nil,
            pieces: pieces,
            missingCategories: missingCategories,
            isCurated: false
        )
    }
}

struct DailyRecommendations: Codable, Hashable {
    var userID: String
    var ownerKey: String
    var day: String
    var occasion: Occasion
    var weather: WeatherContext
    var looks: [DailyLook]
    var generatedAt: Date
    var wardrobeVersion: String
    var model: String?

    var source: RecommendationSource {
        let sources = Set(looks.map(\.source))
        if sources == [.gemini] { return .gemini }
        if sources == [.local] { return .local }
        return .mixed
    }
}

enum RefineAction: Hashable, Identifiable {
    case fresh
    case moreCasual
    case moreElevated
    case warmer
    case lighter
    case differentColors
    case replace(ClothingRole)
    case keep(Set<UUID>)

    var id: String {
        switch self {
        case .fresh: "fresh"
        case .moreCasual: "casual"
        case .moreElevated: "elevated"
        case .warmer: "warmer"
        case .lighter: "lighter"
        case .differentColors: "colors"
        case .replace(let role): "replace-\(role.rawValue)"
        case .keep: "keep"
        }
    }

    var title: String {
        switch self {
        case .fresh: "Regenerate this look"
        case .moreCasual: "More casual"
        case .moreElevated: "More elevated"
        case .warmer: "Warmer"
        case .lighter: "Lighter"
        case .differentColors: "Different colors"
        case .replace(.outerwear): "Replace jacket"
        case .replace(.top): "Replace top"
        case .replace(.bottom): "Replace bottoms"
        case .replace(let role): "Replace \(role.title.lowercased())"
        case .keep: "Keep selected, restyle the rest"
        }
    }

    var instruction: String {
        switch self {
        case .fresh: "Create a different outfit with the same styling intent."
        case .moreCasual: "Make the outfit more casual while staying appropriate for the occasion."
        case .moreElevated: "Make the outfit more polished and elevated while staying appropriate for the occasion."
        case .warmer: "Make the outfit warmer through warmer fabrics or a sensible extra layer."
        case .lighter: "Make the outfit lighter and cooler, removing unnecessary layers."
        case .differentColors: "Keep the styling intent but build it on a different color palette."
        case .replace(let role): "Replace only the \(role.rawValue) with a better alternative. Keep every other piece."
        case .keep: "Keep the selected pieces and restyle everything else around them."
        }
    }
}

struct StyleSignal: Hashable {
    var kind: FeedbackKind
    var lookName: String
    var itemIDs: [UUID]
    var colors: [String]
    var styleTags: [String]
    var createdAt: Date
}

enum DailyKey {
    static func day(_ date: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Ignores wear counts and timestamps so marking an outfit as worn does not invalidate the day's looks.
    static func wardrobeVersion(_ items: [ClothingItem]) -> String {
        let lines = items
            .filter { $0.status == .active }
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { item in
                [
                    item.id.uuidString, item.name, item.category.rawValue, item.primaryColor ?? "",
                    item.formality?.rawValue ?? "", item.warmth?.rawValue ?? "", item.pattern ?? "",
                ].joined(separator: "|")
            }
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in lines.joined(separator: "\n").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return "\(lines.count)-\(String(hash, radix: 16))"
    }
}

enum DailyEditMerge {
    /// The morning generation plus explicit restyles. Further requests stay on device.
    static let aiAttemptLimit = 3

    /// Keeps looks the person already saved or wore, and fills the other intents from the incoming set.
    static func adopt(_ incoming: [DailyLook], keeping current: [DailyLook]) -> [DailyLook] {
        let protected = current.filter { $0.isSaved || $0.wornAt != nil }
        let protectedIntents = Set(protected.map(\.intent))
        let replacement = incoming.filter { !protectedIntents.contains($0.intent) }
        let combined = protected + replacement
        return StylingIntent.allCases.compactMap { intent in combined.first { $0.intent == intent } }
    }
}
