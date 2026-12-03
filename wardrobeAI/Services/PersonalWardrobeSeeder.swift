import Foundation
import SwiftData

struct PersonalWardrobeFile: Decodable {
    var items: [PersonalWardrobeItem]
}

struct PersonalWardrobeItem: Decodable {
    var id: String
    var name: String
    var brand: String?
    var category: String
    var subcategory: String?
    var size: String?
    var fit: String?
    var primaryColor: String?
    var secondaryColors: [String]?
    var colorFamily: String?
    var colorHex: String?
    var pattern: String?
    var texture: String?
    var material: String?
    var sleeveLength: String?
    var collarType: String?
    var neckline: String?
    var silhouette: String?
    var visibleBranding: String?
    var styleClassifications: [String]?
    var formality: String?
    var seasons: [String]?
    var warmth: String?
    var layeringRole: String?
    var occasions: [String]?
    var compatibleColors: [String]?
    var stylingDescription: String?
    var inferredFields: [String]?
    var analysisConfidence: Double?
    var reviewStatus: String?
    var reviewReasons: [String]?
    var dateAdded: String?
    var isActive: Bool?
    var originalImage: String?
    var processedImage: String?
    var thumbnailImage: String?
    var imageFilename: String?
    var analysisSource: String?
}

@MainActor
struct PersonalWardrobeSeeder {
    let context: ModelContext
    private let knownKey = "wardrobe.personalKnownIDs.v1"

    func seedIfNeeded() throws {
        // The bundled catalog belongs to the closet already on this phone. Another account must not receive it.
        guard !UserDefaults.standard.bool(forKey: AccountWardrobe.catalogClosedKey) else { return }
        guard let url = inventoryURL(), let items = load(url) else { return }
        let existing = try context.fetch(FetchDescriptor<ClothingRecord>())
        var known = Set(UserDefaults.standard.stringArray(forKey: knownKey) ?? [])
        var inserted = false
        let existingByID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })

        for item in items where item.name != "Pending analysis" {
            guard let id = UUID(uuidString: item.id) else { continue }
            if let record = existingByID[id] {
                if shouldRefresh(record, from: item) {
                    apply(item, to: record)
                    inserted = true
                }
                known.insert(id.uuidString)
                continue
            }
            if known.contains(id.uuidString) {
                continue
            }
            context.insert(makeRecord(item, id: id))
            known.insert(id.uuidString)
            inserted = true
        }

        if inserted {
            try context.save()
        }
        UserDefaults.standard.set(Array(known).sorted(), forKey: knownKey)
    }

    private func inventoryURL() -> URL? {
        let candidates = ["Wardrobe", "Resources/Wardrobe", nil as String?]
        for directory in candidates {
            if let url = Bundle.main.url(forResource: "wardrobe_inventory", withExtension: "json", subdirectory: directory) {
                return url
            }
        }
        return Bundle.main.url(forResource: "wardrobe_inventory", withExtension: "json")
    }

    private func load(_ url: URL) -> [PersonalWardrobeItem]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PersonalWardrobeFile.self, from: data).items
    }

    private func makeRecord(_ item: PersonalWardrobeItem, id: UUID) -> ClothingRecord {
        let created = parseDate(item.dateAdded) ?? Date()
        let category = mapCategory(item.category)
        let record = ClothingRecord(
            id: id,
            ownerKey: OwnerKey.local,
            name: item.name,
            categoryRaw: category.rawValue,
            subcategoryRaw: mapSubcategory(item.subcategory, category: category).rawValue,
            brand: blank(item.brand),
            primaryColor: blank(item.primaryColor),
            secondaryColors: item.secondaryColors ?? [],
            pattern: blank(item.pattern),
            material: blank(item.material),
            fit: blank(item.fit),
            styleTags: (item.styleClassifications ?? []).map { $0.lowercased() },
            formalityRaw: mapFormality(item.formality)?.rawValue,
            seasonsRaw: (item.seasons ?? []).compactMap { mapSeason($0)?.rawValue },
            warmthRaw: mapWarmth(item.warmth)?.rawValue,
            visualDescription: blank(item.stylingDescription),
            imageFilename: item.imageFilename ?? item.processedImage,
            imagePath: nil,
            purchasePrice: nil,
            purchaseDate: nil,
            statusRaw: (item.isActive ?? true) ? ClothingStatus.active.rawValue : ClothingStatus.archived.rawValue,
            wearCount: 0,
            sourceRaw: ClothingSource.library.rawValue,
            isDemo: false,
            createdAt: created,
            updatedAt: created
        )
        record.size = blank(item.size)
        record.colorFamily = blank(item.colorFamily)
        record.colorHex = blank(item.colorHex)
        record.texture = blank(item.texture)
        record.sleeveLength = blank(item.sleeveLength)
        record.collarType = blank(item.collarType)
        record.neckline = blank(item.neckline)
        record.silhouette = blank(item.silhouette)
        record.visibleBranding = blank(item.visibleBranding)
        record.layeringRole = blank(item.layeringRole)
        record.occasions = item.occasions ?? []
        record.compatibleColors = item.compatibleColors ?? []
        record.analysisConfidence = item.analysisConfidence
        record.reviewStatus = item.reviewStatus
        record.reviewReasons = item.reviewReasons ?? []
        record.originalImage = item.originalImage
        record.processedImage = item.processedImage
        record.thumbnailImage = item.thumbnailImage
        record.inferredFields = item.inferredFields ?? []
        record.analysisSource = item.analysisSource
        return record
    }

    private func shouldRefresh(_ record: ClothingRecord, from item: PersonalWardrobeItem) -> Bool {
        guard let source = item.analysisSource, source.hasPrefix("gemini:") else { return false }
        return record.analysisSource != source
    }

    private func apply(_ item: PersonalWardrobeItem, to record: ClothingRecord) {
        let category = mapCategory(item.category)
        record.name = item.name
        record.categoryRaw = category.rawValue
        record.subcategoryRaw = mapSubcategory(item.subcategory, category: category).rawValue
        record.brand = blank(item.brand)
        record.primaryColor = blank(item.primaryColor)
        record.secondaryColors = item.secondaryColors ?? []
        record.pattern = blank(item.pattern)
        record.material = blank(item.material)
        record.fit = blank(item.fit)
        record.styleTags = (item.styleClassifications ?? []).map { $0.lowercased() }
        record.formalityRaw = mapFormality(item.formality)?.rawValue
        record.seasonsRaw = (item.seasons ?? []).compactMap { mapSeason($0)?.rawValue }
        record.warmthRaw = mapWarmth(item.warmth)?.rawValue
        record.visualDescription = blank(item.stylingDescription)
        record.size = blank(item.size)
        record.colorFamily = blank(item.colorFamily)
        record.colorHex = blank(item.colorHex)
        record.texture = blank(item.texture)
        record.sleeveLength = blank(item.sleeveLength)
        record.collarType = blank(item.collarType)
        record.neckline = blank(item.neckline)
        record.silhouette = blank(item.silhouette)
        record.visibleBranding = blank(item.visibleBranding)
        record.layeringRole = blank(item.layeringRole)
        record.occasions = item.occasions ?? []
        record.compatibleColors = item.compatibleColors ?? []
        record.analysisConfidence = item.analysisConfidence
        record.reviewStatus = item.reviewStatus
        record.reviewReasons = item.reviewReasons ?? []
        record.inferredFields = item.inferredFields ?? []
        record.analysisSource = item.analysisSource
        record.imageFilename = item.imageFilename ?? item.processedImage
        record.updatedAt = Date()
    }

    private func blank(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed == "Unknown" || trimmed == "Pending analysis" { return nil }
        return trimmed
    }

    private func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: value)
    }

    private func mapCategory(_ value: String) -> ClothingCategory {
        switch value.lowercased() {
        case "tops", "top": .tops
        case "bottoms", "bottom": .bottoms
        case "outerwear": .outerwear
        case "shoes", "footwear": .shoes
        case "accessories", "accessory": .accessories
        default: .tops
        }
    }

    private func mapSubcategory(_ value: String?, category: ClothingCategory) -> ClothingSubcategory {
        switch value?.lowercased() {
        case "polo": .polo
        case "t-shirt", "tee", "t shirt": .tShirt
        case "button-down", "oxford", "shirt": .buttonDown
        case "henley": .henley
        case "sweater", "cardigan": .sweater
        case "sweatshirt", "hoodie": .sweatshirt
        case "jeans": .jeans
        case "chinos": .chinos
        case "trousers", "pants", "shorts": .trousers
        case "jacket", "overshirt": .jacket
        case "coat": .coat
        case "blazer": .blazer
        case "sneakers": .sneakers
        case "loafers": .loafers
        case "boots": .boots
        default:
            ClothingSubcategory.options(for: category).first ?? .other
        }
    }

    private func mapFormality(_ value: String?) -> Formality? {
        switch value?.lowercased() {
        case "casual": .casual
        case "smart casual", "smartcasual": .smartCasual
        case "business casual", "office": .office
        case "elevated": .elevated
        case "formal": .formal
        default: nil
        }
    }

    private func mapSeason(_ value: String) -> Season? {
        switch value.lowercased() {
        case "spring": .spring
        case "summer": .summer
        case "fall", "autumn": .autumn
        case "winter": .winter
        default: nil
        }
    }

    private func mapWarmth(_ value: String?) -> Warmth? {
        switch value?.lowercased() {
        case "lightweight", "light": .light
        case "mild": .mild
        case "warm": .warm
        case "heavy": .heavy
        default: nil
        }
    }
}
