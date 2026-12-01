import Foundation

/// Optional direction for the AI Stylist. `aiDecides` leaves occasion and formality to the stylist.
enum StylePreference: String, Codable, CaseIterable, Identifiable, Hashable {
    case aiDecides = "ai-decides"
    case casual
    case elevated
    case goingOut = "going-out"
    case work

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiDecides: "AI decides"
        case .casual: "Casual"
        case .elevated: "Elevated"
        case .goingOut: "Going out"
        case .work: "Work"
        }
    }

    /// Occasion used by the on-device fallback and as the default label for a look.
    var occasion: Occasion? {
        switch self {
        case .aiDecides: nil
        case .casual: .weekend
        case .elevated: .smartCasual
        case .goingOut: .goingOut
        case .work: .office
        }
    }
}

enum AnchorLookRank: String, Codable, CaseIterable, Identifiable, Hashable {
    case bestMatch = "best-match"
    case alternative
    case creative

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bestMatch: "Best match"
        case .alternative: "Alternative"
        case .creative: "Creative interpretation"
        }
    }

    /// The daily intent with the closest local-fallback behavior.
    var intent: StylingIntent {
        switch self {
        case .bestMatch: .reliable
        case .alternative: .elevated
        case .creative: .discovery
        }
    }
}

struct AnchorAnalysis: Codable, Hashable {
    var summary: String
    var isStatement: Bool
    var colorStrategy: String?
    var aesthetic: [String]
}

struct AnchorLook: Identifiable, Codable, Hashable {
    var id: UUID
    var rank: AnchorLookRank
    var name: String
    var occasion: Occasion
    var style: String
    var styleTags: [String]
    var pieces: [OutfitPieceRef]
    /// Why each piece works with the selected garment, keyed by clothing id.
    var pairings: [UUID: String]
    var explanation: String
    var palette: [String]
    var layering: String?
    var tips: [String]
    var missingCategories: [ClothingCategory]
    var source: RecommendationSource
    var isSaved = false
    var wornAt: Date?

    var itemIDs: [UUID] { pieces.map(\.itemID) }

    var signature: [String] {
        pieces.map { "\($0.role.rawValue):\($0.itemID.uuidString)" }.sorted()
    }

    var draft: OutfitDraft {
        OutfitDraft(
            id: id,
            name: name,
            occasion: occasion,
            style: style.isEmpty ? (styleTags.first?.capitalized ?? rank.title) : style,
            explanation: explanation,
            layering: layering,
            adjustments: tips.isEmpty ? nil : tips.joined(separator: " "),
            pieces: pieces,
            missingCategories: missingCategories,
            isCurated: false
        )
    }
}

struct AnchorStyling: Codable, Hashable {
    var anchorID: UUID
    var preference: StylePreference
    var instruction: String
    var analysis: AnchorAnalysis?
    var looks: [AnchorLook]
    var limitation: String?
    var weather: WeatherContext
    var generatedAt: Date
    var wardrobeVersion: String
    var model: String?
    /// Profile aesthetics and colors this result was styled for. A change asks for a new recommendation.
    var styleKey: String = ""

    var source: RecommendationSource {
        let sources = Set(looks.map(\.source))
        if sources == [.gemini] { return .gemini }
        if sources.contains(.gemini) { return .mixed }
        return .local
    }
}

/// Quick refinements for one AI Stylist look. The selected garment stays locked for all of them.
enum AnchorRefineAction: Hashable, Identifiable {
    case replace(ClothingRole)
    case moreCasual
    case moreElevated
    case warmer
    case lessLayering
    case differentColors
    case custom(String)

    var id: String {
        switch self {
        case .replace(let role): "replace-\(role.rawValue)"
        case .moreCasual: "casual"
        case .moreElevated: "elevated"
        case .warmer: "warmer"
        case .lessLayering: "less-layering"
        case .differentColors: "colors"
        case .custom(let text): "custom-\(text)"
        }
    }

    var title: String {
        switch self {
        case .replace(.bottom): "Different pants"
        case .replace(.outerwear): "Replace jacket"
        case .replace(.top): "Different top"
        case .replace(let role): "Replace \(role.title.lowercased())"
        case .moreCasual: "More casual"
        case .moreElevated: "More elevated"
        case .warmer: "Warmer"
        case .lessLayering: "Less layering"
        case .differentColors: "Different colors"
        case .custom(let text): text
        }
    }

    var instruction: String {
        switch self {
        case .replace(let role): "Replace only the \(role.rawValue) with a better alternative. Keep every other piece."
        case .moreCasual: "Make the outfit more casual. Change only what is needed."
        case .moreElevated: "Make the outfit more polished and elevated. Change only what is needed."
        case .warmer: "Make the outfit warmer through warmer fabrics or a sensible extra layer."
        case .lessLayering: "Remove unnecessary layers and keep the outfit lighter."
        case .differentColors: "Keep the direction but build it on a different color combination around the selected garment."
        case .custom(let text): text
        }
    }

    /// The daily refinement with the same on-device behavior, for the fallback path.
    var localEquivalent: RefineAction? {
        switch self {
        case .replace(let role): .replace(role)
        case .moreCasual: .moreCasual
        case .moreElevated: .moreElevated
        case .warmer: .warmer
        case .lessLayering: .lighter
        case .differentColors: .differentColors
        case .custom: nil
        }
    }
}
