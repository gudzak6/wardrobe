import Auth
import CryptoKit
import Foundation
import Functions
import Supabase
import UIKit

enum GeminiGateway {
    struct Analysis: Decodable {
        var name: String?
        var brand: String?
        var category: String?
        var subcategory: String?
        var primaryColor: String?
        var secondaryColors: [String]?
        var pattern: String?
        var material: String?
        var fit: String?
        var styleClassifications: [String]?
        var formality: String?
        var seasons: [String]?
        var warmth: String?
        var compatibleColors: [String]?
        var stylingDescription: String?
        var analysisConfidence: Double?
    }

    struct AnalysisEnvelope: Decodable {
        var analysis: Analysis
    }

    struct OutfitPiece: Decodable {
        var itemId: String
        var role: String
        var name: String?
    }

    struct OutfitPayload: Decodable {
        var name: String
        var occasion: String
        var style: String?
        var explanation: String?
        var layering: String?
        var adjustments: String?
        var missingCategories: [String]?
        var pieces: [OutfitPiece]
    }

    struct OutfitEnvelope: Decodable {
        var outfits: [OutfitPayload]
    }

    private static var enrichmentCache: [String: Analysis] = [:]

    static func analyze(image: UIImage, draft: ClothingItem, maxSide: CGFloat = 1280, quality: CGFloat = 0.72) async -> ClothingItem? {
        guard let data = jpeg(image, maxSide: maxSide, quality: quality), let analysis = await fetchAnalysis(data: data) else { return nil }
        return apply(analysis, to: draft)
    }

    /// Fills gaps from one photograph and reuses that result for the same image.
    /// Values already supplied by the retailer are left in place.
    static func enrich(image: UIImage, draft: ClothingItem) async -> ClothingItem {
        guard let data = jpeg(image) else { return draft }
        let key = digest(data)
        if let cached = enrichmentCache[key] {
            return mergingRetailerPreferred(cached, into: draft)
        }
        guard let analysis = await fetchAnalysis(data: data) else { return draft }
        if enrichmentCache.count > 24 { enrichmentCache.removeAll() }
        enrichmentCache[key] = analysis
        return mergingRetailerPreferred(analysis, into: draft)
    }

    private static func fetchAnalysis(data: Data) async -> Analysis? {
        guard let client = RotationSupabase.client, await hasSession(client) else { return nil }
        do {
            let envelope: AnalysisEnvelope = try await client.functions.invoke(
                "analyze-clothing",
                options: FunctionInvokeOptions(body: [
                    "imageBase64": data.base64EncodedString(),
                    "mimeType": "image/jpeg",
                ])
            )
            return envelope.analysis
        } catch {
            return nil
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func outfits(items: [ClothingItem], request: StylingRequest, count: Int = 3) async -> [OutfitDraft]? {
        let active = items.filter { $0.status == .active }
        guard active.count >= 2, let client = RotationSupabase.client, await hasSession(client) else { return nil }
        let payload = OutfitRequest(items: active, request: request, count: count)
        do {
            let envelope: OutfitEnvelope = try await client.functions.invoke(
                "generate-outfits",
                options: FunctionInvokeOptions(body: payload)
            )
            let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
            return envelope.outfits.compactMap { draft(from: $0, items: byID) }
        } catch {
            return nil
        }
    }

    static func hasSession(_ client: SupabaseClient) async -> Bool {
        do {
            _ = try await client.auth.session
            return true
        } catch {
            return false
        }
    }

    private static func jpeg(_ image: UIImage, maxSide: CGFloat = 1280, quality: CGFloat = 0.72) -> Data? {
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let target = CGSize(width: max(image.size.width * scale, 1), height: max(image.size.height * scale, 1))
        let renderer = UIGraphicsImageRenderer(size: target)
        let scaled = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return scaled.jpegData(compressionQuality: quality)
    }

    private static func apply(_ analysis: Analysis, to draft: ClothingItem) -> ClothingItem {
        var item = draft
        if let name = clean(analysis.name) { item.name = name }
        item.brand = clean(analysis.brand)
        if let category = category(analysis.category) {
            item.category = category
            item.subcategory = subcategory(analysis.subcategory, category: category)
        }
        item.primaryColor = clean(analysis.primaryColor)
        item.secondaryColors = analysis.secondaryColors ?? []
        item.pattern = clean(analysis.pattern)
        item.material = clean(analysis.material)
        item.fit = clean(analysis.fit)
        item.styleTags = (analysis.styleClassifications ?? []).map { $0.lowercased() }
        item.formality = formality(analysis.formality)
        item.seasons = (analysis.seasons ?? []).compactMap(season)
        item.warmth = warmth(analysis.warmth)
        item.compatibleColors = analysis.compatibleColors ?? []
        item.visualDescription = clean(analysis.stylingDescription)
        item.analysisConfidence = analysis.analysisConfidence
        item.reviewStatus = "needsReview"
        return item
    }

    static func mergingRetailerPreferred(_ analysis: Analysis, into draft: ClothingItem) -> ClothingItem {
        var item = draft
        func blank(_ value: String?) -> Bool {
            value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
        }
        func remember(_ field: String) {
            if !item.inferredFields.contains(field) { item.inferredFields.append(field) }
        }
        if blank(item.name), let name = clean(analysis.name) {
            item.name = name
            remember("name")
        }
        if blank(item.brand), let brand = clean(analysis.brand) {
            item.brand = brand
            remember("brand")
        }
        if let parsedCategory = category(analysis.category) {
            item.category = parsedCategory
            item.subcategory = subcategory(analysis.subcategory, category: parsedCategory)
            remember("category")
        }
        if blank(item.primaryColor), let color = clean(analysis.primaryColor) {
            item.primaryColor = color
            remember("primaryColor")
        }
        if item.secondaryColors.isEmpty, let colors = analysis.secondaryColors?.filter({ !$0.isEmpty }), !colors.isEmpty {
            item.secondaryColors = colors
            remember("secondaryColors")
        }
        if blank(item.pattern), let pattern = clean(analysis.pattern) {
            item.pattern = pattern
            remember("pattern")
        }
        if blank(item.material), let material = clean(analysis.material) {
            item.material = material
            remember("material")
        }
        if blank(item.fit), let fit = clean(analysis.fit) {
            item.fit = fit
            remember("fit")
        }
        if item.styleTags.isEmpty {
            let tags = (analysis.styleClassifications ?? []).map { $0.lowercased() }.filter { !$0.isEmpty }
            if !tags.isEmpty {
                item.styleTags = tags
                remember("style")
            }
        }
        if item.formality == nil, let parsedFormality = formality(analysis.formality) {
            item.formality = parsedFormality
            remember("formality")
        }
        if item.seasons.isEmpty {
            let parsedSeasons = (analysis.seasons ?? []).compactMap(season)
            if !parsedSeasons.isEmpty {
                item.seasons = parsedSeasons
                remember("seasons")
            }
        }
        if item.warmth == nil, let parsedWarmth = warmth(analysis.warmth) {
            item.warmth = parsedWarmth
            remember("warmth")
        }
        if item.compatibleColors.isEmpty, let colors = analysis.compatibleColors?.filter({ !$0.isEmpty }), !colors.isEmpty {
            item.compatibleColors = colors
            remember("compatibleColors")
        }
        if blank(item.visualDescription), let description = clean(analysis.stylingDescription) {
            item.visualDescription = description
            remember("visualDescription")
        }
        if let confidence = analysis.analysisConfidence {
            item.analysisConfidence = confidence
        }
        item.reviewStatus = "needsReview"
        return item
    }

    private static func draft(from outfit: OutfitPayload, items: [UUID: ClothingItem]) -> OutfitDraft? {
        var pieces: [OutfitPieceRef] = []
        for (index, piece) in outfit.pieces.enumerated() {
            guard let id = UUID(uuidString: piece.itemId), let item = items[id] else { continue }
            pieces.append(OutfitPieceRef(
                id: UUID(),
                itemID: id,
                role: ClothingRole(rawValue: piece.role) ?? item.role,
                order: index,
                isLocked: false,
                itemName: piece.name ?? item.name
            ))
        }
        guard pieces.contains(where: { $0.role == .top }), pieces.contains(where: { $0.role == .bottom }) else { return nil }
        let missing = (outfit.missingCategories ?? []).compactMap { name -> ClothingCategory? in
            switch name.lowercased() {
            case "shoes", "footwear": .shoes
            case "tops", "top": .tops
            case "bottoms", "bottom": .bottoms
            case "outerwear": .outerwear
            case "accessories", "accessory": .accessories
            default: nil
            }
        }
        return OutfitDraft(
            id: UUID(),
            name: outfit.name,
            occasion: occasion(outfit.occasion),
            style: outfit.style ?? "",
            explanation: outfit.explanation ?? "",
            layering: clean(outfit.layering),
            adjustments: clean(outfit.adjustments),
            pieces: pieces,
            missingCategories: missing,
            isCurated: false
        )
    }

    private static func clean(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed.lowercased() == "null" || trimmed == "Unknown" { return nil }
        return trimmed
    }

    private static func category(_ value: String?) -> ClothingCategory? {
        switch value?.lowercased() {
        case "tops", "top": .tops
        case "bottoms", "bottom": .bottoms
        case "outerwear": .outerwear
        case "footwear", "shoes": .shoes
        case "accessories", "accessory": .accessories
        default: nil
        }
    }

    private static func subcategory(_ value: String?, category: ClothingCategory) -> ClothingSubcategory {
        switch value?.lowercased() {
        case "t-shirt", "tee", "t shirt": .tShirt
        case "polo": .polo
        case "sweater", "cardigan": .sweater
        case "sweatshirt", "hoodie": .sweatshirt
        case "button-down", "oxford", "shirt": .buttonDown
        case "henley": .henley
        case "jeans": .jeans
        case "chinos": .chinos
        case "trousers", "pants", "shorts": .trousers
        case "jacket", "overshirt": .jacket
        case "coat": .coat
        case "blazer": .blazer
        case "sneakers": .sneakers
        case "loafers": .loafers
        case "boots": .boots
        default: ClothingSubcategory.options(for: category).first ?? .other
        }
    }

    private static func formality(_ value: String?) -> Formality? {
        switch value?.lowercased() {
        case "casual": .casual
        case "smart casual", "smartcasual": .smartCasual
        case "business casual", "office": .office
        case "formal", "elevated": .formal
        default: nil
        }
    }

    private static func season(_ value: String) -> Season? {
        switch value.lowercased() {
        case "spring": .spring
        case "summer": .summer
        case "fall", "autumn": .autumn
        case "winter": .winter
        default: nil
        }
    }

    private static func warmth(_ value: String?) -> Warmth? {
        switch value?.lowercased() {
        case "lightweight", "light": .light
        case "mild": .mild
        case "warm": .warm
        case "heavy": .heavy
        default: nil
        }
    }

    static func occasion(_ value: String) -> Occasion {
        Occasion.parse(value) ?? .everyday
    }
}

private struct OutfitRequest: Encodable {
    var items: [ClothingPayload]
    var occasion: String?
    var aesthetics: [String]
    var season: String?
    var temperature: String?
    var preferredColors: [String]
    var requiredIDs: [String]
    var excludedIDs: [String]
    var lockedIDs: [String]
    var layering: String
    var count: Int

    init(items: [ClothingItem], request: StylingRequest, count: Int) {
        self.items = items.map(ClothingPayload.init)
        self.occasion = request.occasion?.title
        self.aesthetics = request.aesthetics
        self.season = request.season?.title
        self.temperature = request.temperature?.title
        self.preferredColors = request.preferredColors
        self.requiredIDs = request.requiredIDs.map(\.uuidString)
        self.excludedIDs = request.excludedIDs.map(\.uuidString)
        self.lockedIDs = request.lockedIDs.map(\.uuidString)
        self.layering = request.layering.rawValue
        self.count = count
    }
}

private struct ClothingPayload: Encodable {
    var id: String
    var name: String
    var category: String
    var subcategory: String
    var brand: String?
    var primaryColor: String?
    var pattern: String?
    var material: String?
    var fit: String?
    var formality: String?
    var seasons: [String]
    var warmth: String?
    var styleClassifications: [String]
    var compatibleColors: [String]

    init(_ item: ClothingItem) {
        id = item.id.uuidString
        name = item.name
        category = item.category.title
        subcategory = item.subcategory.title
        brand = item.brand
        primaryColor = item.primaryColor
        pattern = item.pattern
        material = item.material
        fit = item.fit
        formality = item.formality?.title
        seasons = item.seasons.map(\.title)
        warmth = item.warmth?.title
        styleClassifications = item.styleTags
        compatibleColors = item.compatibleColors
    }
}
