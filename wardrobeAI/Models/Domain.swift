import Foundation

enum ClothingCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case tops, bottoms, outerwear, shoes, accessories

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tops: "Tops"
        case .bottoms: "Bottoms"
        case .outerwear: "Outerwear"
        case .shoes: "Shoes"
        case .accessories: "Accessories"
        }
    }

    var role: ClothingRole {
        switch self {
        case .tops: .top
        case .bottoms: .bottom
        case .outerwear: .outerwear
        case .shoes: .footwear
        case .accessories: .accessory
        }
    }
}

enum ClothingSubcategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case tShirt = "t-shirt"
    case polo
    case sweater
    case sweatshirt
    case buttonDown = "button-down"
    case henley
    case jeans
    case chinos
    case trousers
    case jacket
    case coat
    case blazer
    case sneakers
    case loafers
    case boots
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tShirt: "T-shirt"
        case .polo: "Polo"
        case .sweater: "Sweater"
        case .sweatshirt: "Sweatshirt"
        case .buttonDown: "Button-down"
        case .henley: "Henley"
        case .jeans: "Jeans"
        case .chinos: "Chinos"
        case .trousers: "Trousers"
        case .jacket: "Jacket"
        case .coat: "Coat"
        case .blazer: "Blazer"
        case .sneakers: "Sneakers"
        case .loafers: "Loafers"
        case .boots: "Boots"
        case .other: "Other"
        }
    }

    var category: ClothingCategory {
        switch self {
        case .tShirt, .polo, .sweater, .sweatshirt, .buttonDown, .henley:
            .tops
        case .jeans, .chinos, .trousers:
            .bottoms
        case .jacket, .coat, .blazer:
            .outerwear
        case .sneakers, .loafers, .boots:
            .shoes
        case .other:
            .accessories
        }
    }

    static func options(for category: ClothingCategory) -> [ClothingSubcategory] {
        let matched = allCases.filter { $0.category == category && $0 != .other }
        return matched.isEmpty ? [.other] : matched
    }
}

enum ClothingRole: String, Codable, CaseIterable, Identifiable, Hashable {
    case outerwear, top, bottom, footwear, accessory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .outerwear: "Outerwear"
        case .top: "Top"
        case .bottom: "Bottom"
        case .footwear: "Footwear"
        case .accessory: "Accessory"
        }
    }

    var category: ClothingCategory {
        switch self {
        case .outerwear: .outerwear
        case .top: .tops
        case .bottom: .bottoms
        case .footwear: .shoes
        case .accessory: .accessories
        }
    }
}

enum Occasion: String, Codable, CaseIterable, Identifiable, Hashable {
    case everyday
    case smartCasual
    case office
    case dinner
    case dateNight
    case weekend
    case formal
    case travel
    case goingOut

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everyday: "Everyday"
        case .smartCasual: "Smart casual"
        case .office: "Work"
        case .dinner: "Dinner"
        case .dateNight: "Date night"
        case .weekend: "Weekend"
        case .formal: "Formal"
        case .travel: "Travel"
        case .goingOut: "Going out"
        }
    }

    var formality: Formality {
        switch self {
        case .everyday, .weekend, .travel: .casual
        case .smartCasual: .smartCasual
        case .office: .office
        case .dinner, .dateNight, .goingOut: .elevated
        case .formal: .formal
        }
    }

    static let daily: [Occasion] = [.everyday, .office, .smartCasual, .dinner, .dateNight, .weekend, .goingOut, .formal]

    static func parse(_ value: String?) -> Occasion? {
        switch value?.lowercased().trimmingCharacters(in: .whitespaces) {
        case "everyday", "casual": .everyday
        case "smart casual", "smartcasual", "smart-casual": .smartCasual
        case "work", "office", "business casual": .office
        case "dinner": .dinner
        case "date night", "datenight", "date": .dateNight
        case "weekend": .weekend
        case "formal", "formal event": .formal
        case "travel": .travel
        case "going out", "goingout", "night out": .goingOut
        default: nil
        }
    }
}

enum Formality: String, Codable, CaseIterable, Identifiable, Hashable {
    case casual
    case smartCasual
    case office
    case elevated
    case formal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .casual: "Casual"
        case .smartCasual: "Smart casual"
        case .office: "Office"
        case .elevated: "Elevated"
        case .formal: "Formal"
        }
    }

    var rank: Int {
        switch self {
        case .casual: 0
        case .smartCasual: 1
        case .office: 2
        case .elevated: 3
        case .formal: 4
        }
    }
}

enum Season: String, Codable, CaseIterable, Identifiable, Hashable {
    case spring, summer, autumn, winter

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum Warmth: String, Codable, CaseIterable, Identifiable, Hashable {
    case light, mild, warm, heavy

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum ClothingStatus: String, Codable, CaseIterable, Identifiable, Hashable {
    case active, archived, pending, returned

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum PurchaseStatus: String, Codable, CaseIterable, Identifiable, Hashable {
    case ordered, received, returned

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum ClothingSource: String, Codable, Hashable {
    case demo, camera, library, screenshot, manual, productLink, qr
}

enum LayeringPreference: String, Codable, CaseIterable, Identifiable, Hashable {
    case none, light, standard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "No layer"
        case .light: "Light"
        case .standard: "As needed"
        }
    }
}

enum TemperatureFeel: String, Codable, CaseIterable, Identifiable, Hashable {
    case cold, cool, mild, warm, hot

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var wantsLayer: Bool { self == .cold || self == .cool }
    var isWarm: Bool { self == .warm || self == .hot }

    var warmer: TemperatureFeel {
        switch self {
        case .hot: .warm
        case .warm: .mild
        case .mild: .cool
        case .cool, .cold: .cold
        }
    }

    var lighter: TemperatureFeel {
        switch self {
        case .cold: .cool
        case .cool: .mild
        case .mild: .warm
        case .warm, .hot: .hot
        }
    }

    static func from(celsius: Double) -> TemperatureFeel {
        switch celsius {
        case ..<5: .cold
        case ..<13: .cool
        case ..<20: .mild
        case ..<27: .warm
        default: .hot
        }
    }
}

enum FeedbackKind: String, Codable, Hashable {
    case liked, disliked, worn, saved, replaced
}

struct ClothingItem: Identifiable, Codable, Hashable {
    var id: UUID
    var ownerKey: String
    var name: String
    var category: ClothingCategory
    var subcategory: ClothingSubcategory
    var brand: String?
    var primaryColor: String?
    var secondaryColors: [String]
    var pattern: String?
    var material: String?
    var fit: String?
    var styleTags: [String]
    var formality: Formality?
    var seasons: [Season]
    var warmth: Warmth?
    var visualDescription: String?
    var size: String? = nil
    var colorFamily: String? = nil
    var colorHex: String? = nil
    var texture: String? = nil
    var sleeveLength: String? = nil
    var collarType: String? = nil
    var neckline: String? = nil
    var silhouette: String? = nil
    var visibleBranding: String? = nil
    var layeringRole: String? = nil
    var occasions: [String] = []
    var compatibleColors: [String] = []
    var analysisConfidence: Double? = nil
    var reviewStatus: String? = nil
    var reviewReasons: [String] = []
    var originalImage: String? = nil
    var processedImage: String? = nil
    var thumbnailImage: String? = nil
    var inferredFields: [String] = []
    var imageFilename: String?
    var imagePath: String?
    var purchasePrice: Double?
    var purchaseDate: Date?
    var productURL: String? = nil
    var status: ClothingStatus
    var wearCount: Int
    var source: ClothingSource
    var isDemo: Bool
    var createdAt: Date
    var updatedAt: Date

    var role: ClothingRole { category.role }

    var detailLine: String {
        let brandName = brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if brandName.isEmpty { return category.title }
        return "\(brandName) · \(category.title)"
    }

    var needsReview: Bool {
        reviewStatus == "needsReview"
    }

    static func draft(source: ClothingSource, ownerKey: String = OwnerKey.local) -> ClothingItem {
        let now = Date()
        return ClothingItem(
            id: UUID(),
            ownerKey: ownerKey,
            name: "",
            category: .tops,
            subcategory: .tShirt,
            brand: nil,
            primaryColor: nil,
            secondaryColors: [],
            pattern: nil,
            material: nil,
            fit: nil,
            styleTags: [],
            formality: nil,
            seasons: [],
            warmth: nil,
            visualDescription: nil,
            imageFilename: nil,
            imagePath: nil,
            purchasePrice: nil,
            purchaseDate: nil,
            status: .active,
            wearCount: 0,
            source: source,
            isDemo: false,
            createdAt: now,
            updatedAt: now
        )
    }
}

struct OutfitPieceRef: Identifiable, Codable, Hashable {
    var id: UUID
    var itemID: UUID
    var role: ClothingRole
    var order: Int
    var isLocked: Bool
    var itemName: String
}

struct Outfit: Identifiable, Codable, Hashable {
    var id: UUID
    var ownerKey: String
    var name: String
    var occasion: Occasion
    var style: String
    var explanation: String
    var layering: String?
    var adjustments: String?
    var isFavorite: Bool
    var isDemo: Bool
    var pieces: [OutfitPieceRef]
    var createdAt: Date
    var updatedAt: Date

    var signature: [String] {
        pieces
            .map { "\($0.role.rawValue):\($0.itemID.uuidString)" }
            .sorted()
    }
}

struct OutfitDraft: Identifiable, Hashable {
    var id: UUID
    var name: String
    var occasion: Occasion
    var style: String
    var explanation: String
    var layering: String?
    var adjustments: String?
    var pieces: [OutfitPieceRef]
    var missingCategories: [ClothingCategory]
    var isCurated: Bool

    var signature: [String] {
        pieces
            .map { "\($0.role.rawValue):\($0.itemID.uuidString)" }
            .sorted()
    }
}

struct WearEvent: Identifiable, Codable, Hashable {
    var id: UUID
    var ownerKey: String
    var outfitID: UUID
    var wornOn: Date
}

struct Purchase: Identifiable, Codable, Hashable {
    var id: UUID
    var ownerKey: String
    var clothingID: UUID?
    var productName: String
    var brand: String?
    var retailer: String?
    var productURL: String?
    var price: Double?
    var purchasedOn: Date?
    var status: PurchaseStatus
    var imagePath: String?
    var createdAt: Date
    var updatedAt: Date
}

struct OutfitFeedback: Identifiable, Codable, Hashable {
    var id: UUID
    var ownerKey: String
    var outfitID: UUID
    var kind: FeedbackKind
    var reason: String?
    var createdAt: Date
}

struct UserProfile: Identifiable, Codable, Hashable {
    var id: UUID
    var displayName: String
    var aesthetics: [String]
    var preferredColors: [String]
    var preferredOccasions: [String]
    var createdAt: Date
    var updatedAt: Date

    static let localID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!

    static func empty() -> UserProfile {
        let now = Date()
        return UserProfile(
            id: localID,
            displayName: "",
            aesthetics: [],
            preferredColors: [],
            preferredOccasions: [],
            createdAt: now,
            updatedAt: now
        )
    }
}

enum OwnerKey {
    static let demo = "demo"
    static let local = "local"
}

enum SessionMode: String, Codable {
    case signedOut
    case demo
    case local
}

enum AppearanceSetting: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

struct StylingRequest: Equatable {
    var occasion: Occasion?
    var aesthetics: [String] = []
    var season: Season?
    var temperature: TemperatureFeel?
    var preferredColors: [String] = []
    var requiredIDs: [UUID] = []
    var excludedIDs: Set<UUID> = []
    var lockedIDs: Set<UUID> = []
    var layering: LayeringPreference = .standard
}

struct WardrobeReadiness: Equatable {
    var missingEssentials: [ClothingCategory]
    var missingShoes: Bool

    var canDress: Bool { missingEssentials.isEmpty }

    var guidance: String {
        if !missingEssentials.isEmpty {
            let names = missingEssentials.map { $0.title.lowercased() }.joined(separator: " and ")
            return "Add \(names) before Rotation can dress you. Outfits use only clothes that are already in the closet."
        }
        if missingShoes {
            return "Shoes are not in this wardrobe yet. These outfits stop at the clothing you already own."
        }
        return ""
    }
}

enum PieceVisual: Identifiable {
    case present(OutfitPieceRef, ClothingItem)
    case missing(OutfitPieceRef)

    var id: UUID {
        switch self {
        case .present(let piece, _): piece.id
        case .missing(let piece): piece.id
        }
    }

    var piece: OutfitPieceRef {
        switch self {
        case .present(let piece, _): piece
        case .missing(let piece): piece
        }
    }
}

enum ClosetSort: String, CaseIterable, Identifiable {
    case recent
    case mostWorn
    case leastWorn
    case name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: "Recently added"
        case .mostWorn: "Most worn"
        case .leastWorn: "Least worn"
        case .name: "Name"
        }
    }
}

struct ClosetQuery: Equatable {
    var text = ""
    var category: ClothingCategory?
    var color: String?
    var brand: String?
    var style: String?
    var season: Season?
    var formality: Formality?
    var sort: ClosetSort = .recent

    var activeFilterCount: Int {
        [category != nil, color != nil, brand != nil, style != nil, season != nil, formality != nil]
            .filter { $0 }
            .count
    }

    func apply(to items: [ClothingItem]) -> [ClothingItem] {
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = items.filter { item in
            if item.status != .active { return false }
            if let category, item.category != category { return false }
            if let color, item.primaryColor?.caseInsensitiveCompare(color) != .orderedSame { return false }
            if let brand, item.brand?.caseInsensitiveCompare(brand) != .orderedSame { return false }
            if let style, !item.styleTags.contains(where: { $0.caseInsensitiveCompare(style) == .orderedSame }) {
                return false
            }
            if let season, !item.seasons.contains(season) { return false }
            if let formality, item.formality != formality { return false }
            if !needle.isEmpty {
                let haystack = [
                    item.name,
                    item.brand ?? "",
                    item.primaryColor ?? "",
                    item.category.title,
                    item.subcategory.title,
                    item.material ?? "",
                    item.visualDescription ?? ""
                ].joined(separator: " ").lowercased()
                if !haystack.contains(needle) { return false }
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            switch sort {
            case .recent:
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.name < rhs.name
            case .mostWorn:
                if lhs.wearCount != rhs.wearCount { return lhs.wearCount > rhs.wearCount }
                return lhs.name < rhs.name
            case .leastWorn:
                if lhs.wearCount != rhs.wearCount { return lhs.wearCount < rhs.wearCount }
                return lhs.name < rhs.name
            case .name:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }
}

enum StyleVocabulary {
    static let aesthetics = ["Quiet", "Tailored", "Relaxed", "Classic", "Tonal"]
    static let colors = ["Black", "White", "Navy", "Blue", "Grey", "Beige", "Cream", "Brown", "Olive", "Green"]

    static func tags(for aesthetics: [String]) -> Set<String> {
        var tags: Set<String> = []
        for name in aesthetics {
            switch name.lowercased() {
            case "quiet":
                tags.formUnion(["tonal", "classic"])
            case "tailored":
                tags.formUnion(["office", "classic", "smart"])
            case "relaxed":
                tags.formUnion(["relaxed", "weekend"])
            case "classic":
                tags.insert("classic")
            case "tonal":
                tags.insert("tonal")
            default:
                tags.insert(name.lowercased())
            }
        }
        return tags
    }
}

enum RotationGreeting {
    static func line(name: String, date: Date = .now) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let hello: String
        switch hour {
        case 5..<12: hello = "Good morning"
        case 12..<17: hello = "Good afternoon"
        default: hello = "Good evening"
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return hello }
        return "\(hello), \(trimmed)"
    }

    static func dateLine(_ date: Date = .now) -> String {
        date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }
}
