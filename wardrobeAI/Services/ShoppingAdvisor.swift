import Foundation
import Supabase

enum PurchaseRecommendation: String, Codable, Equatable {
    case buy, consider, skip

    var title: String {
        switch self {
        case .buy: "Buy"
        case .consider: "Consider"
        case .skip: "Skip"
        }
    }
}

enum PurchaseIntent: String, CaseIterable, Identifiable {
    case unspecified, addition, replacement

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unspecified: "No stated intent"
        case .addition: "Adding something new"
        case .replacement: "Replacing a piece"
        }
    }

    var requestValue: String? {
        switch self {
        case .unspecified: nil
        case .addition: "addition"
        case .replacement: "replacement"
        }
    }
}

struct ProductVariantChoice: Equatable, Identifiable, Codable {
    var color: String?
    var name: String?
    var imageURL: String?

    var id: String { "\(color ?? "")|\(imageURL ?? "")|\(name ?? "")" }
}

struct ProspectiveProduct: Equatable, Codable {
    var name = ""
    var brand = ""
    var price: Double?
    var currency: String?
    var imageURL: String?
    var summary = ""
    var category: ClothingCategory?
    var subcategory: ClothingSubcategory?
    var color = ""
    var material = ""
    var fit = ""
    var silhouette = ""
    var styleTags: [String] = []
    var formality: Formality?
    var productURL: String?
    var variants: [ProductVariantChoice] = []
    var recoveredFromLink = false

    var needsReview: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || category == nil
            || color.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || variants.count > 1
    }

    var colorName: String? { Self.blank(color) }
    var materialName: String? { Self.blank(material) }
    var fitName: String? { Self.blank(fit) }

    var priceLine: String? {
        guard let price else { return nil }
        let amount = price.formatted(.number.precision(.fractionLength(0...2)))
        if let currency = Self.blank(currency) { return "\(currency.uppercased()) \(amount)" }
        return amount
    }

    func selecting(_ variant: ProductVariantChoice) -> ProspectiveProduct {
        var copy = self
        if let color = Self.blank(variant.color) { copy.color = color }
        if let imageURL = variant.imageURL { copy.imageURL = imageURL }
        if copy.name.isEmpty, let name = Self.blank(variant.name) { copy.name = name }
        return copy
    }

    static func from(item: ClothingItem) -> ProspectiveProduct {
        let confirmed = !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || item.primaryColor?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            || item.visualDescription?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        return ProspectiveProduct(
            name: item.name,
            brand: item.brand ?? "",
            price: item.purchasePrice,
            currency: nil,
            imageURL: nil,
            summary: item.visualDescription ?? "",
            category: confirmed ? item.category : nil,
            subcategory: confirmed ? item.subcategory : nil,
            color: item.primaryColor ?? "",
            material: item.material ?? "",
            fit: item.fit ?? "",
            silhouette: item.silhouette ?? "",
            styleTags: item.styleTags,
            formality: item.formality,
            productURL: item.productURL,
            variants: []
        )
    }

    private static func blank(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct SuggestedOutfit: Equatable, Identifiable {
    var id = UUID()
    var name: String
    var itemIDs: [UUID]
    var alreadyPossible: Bool
    var note: String
}

struct PurchaseAnalysis: Equatable {
    var recommendation: PurchaseRecommendation
    var uniqueness: Double?
    var versatility: Double?
    var style: Double?
    var gapScore: Double?
    var value: Double?
    var overall: Int
    var summary: String
    var reasonsToBuy: [String]
    var reasonsToSkip: [String]
    var similarIDs: [UUID]
    var compatibleIDs: [UUID]
    var outfits: [SuggestedOutfit]
    var newCombinationCount: Int
    var alreadyPossibleCount: Int
    var gap: String?
    var confidence: Double?
    var missing: [String]
}

enum ShoppingAdvisorFailure: Error, Equatable {
    case rejected(String)
    case unavailable(String)
    case needsAccount(String)
    case analysisFailed(String)

    var message: String {
        switch self {
        case .rejected(let message), .unavailable(let message), .needsAccount(let message), .analysisFailed(let message):
            message
        }
    }
}

enum ShoppingAdvisorService {
    private static var pages: [String: ProspectiveProduct] = [:]

    static func extract(_ raw: String) async -> Result<ProspectiveProduct, ShoppingAdvisorFailure> {
        let url: URL
        switch ProductURLPolicy.decide(raw) {
        case .rejected(let message):
            return .failure(.rejected(message))
        case .allowed(let allowed):
            url = allowed
        }
        let key = ProductURLPolicy.canonical(url)
        if let cached = pages[key] { return .success(cached) }
        guard let client = RotationSupabase.client, await GeminiGateway.hasSession(client) else {
            return .failure(.needsAccount("Sign in from Profile to use the shopping advisor."))
        }
        let remote = Task { await remoteExtract(client: client, url: url) }
        if let local = await DeviceProductFetch.load(url), isUsable(local) {
            if !local.recoveredFromLink { return store(local, key: key) }
            if let fuller = await within(3, { await remote.value }), case .success(let product) = fuller, isUsable(product) {
                return store(product, key: key)
            }
            return store(local, key: key)
        }
        switch await remote.value {
        case .success(let product) where isUsable(product):
            return store(product, key: key)
        case .success:
            return .failure(.unavailable("This retailer blocked the automatic read. Use a screenshot or enter the details."))
        case .failure(let failure):
            return .failure(failure)
        }
    }

    private static func remoteExtract(client: SupabaseClient, url: URL) async -> Result<ProspectiveProduct, ShoppingAdvisorFailure> {
        do {
            let envelope: ExtractEnvelope = try await client.functions.invoke(
                "extract-product",
                options: FunctionInvokeOptions(body: ["url": url.absoluteString])
            )
            switch envelope.outcome {
            case "ready":
                guard let product = envelope.product?.product(url: url), isUsable(product) else {
                    return .failure(.unavailable("Automatic import isn't available for this page."))
                }
                return .success(product)
            case "rejected":
                return .failure(.rejected(envelope.reason ?? "Enter a product page link."))
            default:
                return .failure(.unavailable(envelope.reason ?? "Automatic import isn't available for this page."))
            }
        } catch {
            return .failure(.unavailable("This retailer blocked the automatic read. Use a screenshot or enter the details."))
        }
    }

    private static func store(_ product: ProspectiveProduct, key: String) -> Result<ProspectiveProduct, ShoppingAdvisorFailure> {
        if pages.count > 24 { pages.removeAll() }
        pages[key] = product
        return .success(product)
    }

    private static func isUsable(_ product: ProspectiveProduct) -> Bool {
        let name = product.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return false }
        let placeholders = ["client challenge", "access denied", "just a moment", "attention required", "robot check", "enable javascript"]
        return !placeholders.contains { name.contains($0) }
    }

    private static func within<T>(_ seconds: Double, _ work: @escaping () async -> T) async -> T? {
        await withTaskGroup(of: Optional<T>.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    static func analyze(
        product: ProspectiveProduct,
        similar: [SimilarityMatch],
        compatible: [ClothingItem],
        distribution: WardrobeDistribution,
        wardrobe: [ClothingItem],
        profile: UserProfile,
        budget: String?,
        intent: PurchaseIntent
    ) async -> Result<PurchaseAnalysis, ShoppingAdvisorFailure> {
        guard let client = RotationSupabase.client, await GeminiGateway.hasSession(client) else {
            return .failure(.needsAccount("Sign in from Profile to use the shopping advisor."))
        }
        let byID = Dictionary(uniqueKeysWithValues: wardrobe.map { ($0.id, $0) })
        let request = AnalyzeRequest(
            product: ProductPayload(product),
            similar: similar.compactMap { match in byID[match.itemID].map(ItemPayload.init) },
            compatible: compatible.map(ItemPayload.init),
            distribution: DistributionPayload(distribution),
            preferences: PreferencePayload(profile),
            budget: blank(budget),
            intent: intent.requestValue
        )
        do {
            let envelope: AnalyzeEnvelope = try await client.functions.invoke(
                "analyze-purchase",
                options: FunctionInvokeOptions(body: request)
            )
            return .success(envelope.analysis.validated(in: byID))
        } catch {
            return .failure(.analysisFailed("The recommendation could not be written. You can try again."))
        }
    }

    private static func blank(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct ExtractEnvelope: Decodable {
    var outcome: String
    var reason: String?
    var product: ExtractedProductDTO?
}

private struct ExtractedProductDTO: Decodable {
    var name: String?
    var brand: String?
    var price: Double?
    var currency: String?
    var imageURL: String?
    var description: String?
    var category: String?
    var subcategory: String?
    var color: String?
    var material: String?
    var fit: String?
    var silhouette: String?
    var styleTags: [String]?
    var formality: String?
    var productURL: String?
    var variants: [VariantDTO]?

    func product(url: URL) -> ProspectiveProduct {
        let parsedCategory = ClothingCategory(advisor: category)
        var parsedSubcategory = ClothingSubcategory(rawValue: subcategory ?? "")
        if let parsedCategory, let candidate = parsedSubcategory, candidate != .other, candidate.category != parsedCategory {
            parsedSubcategory = nil
        }
        if parsedCategory == nil { parsedSubcategory = nil }
        return ProspectiveProduct(
            name: name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            brand: brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            price: price,
            currency: currency,
            imageURL: imageURL,
            summary: description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            category: parsedCategory,
            subcategory: parsedSubcategory,
            color: color?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            material: material?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            fit: fit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            silhouette: silhouette?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            styleTags: styleTags ?? [],
            formality: Formality(rawValue: formality ?? ""),
            productURL: productURL ?? url.absoluteString,
            variants: (variants ?? []).map { ProductVariantChoice(color: $0.color, name: $0.name, imageURL: $0.imageURL) }
        )
    }
}

private struct VariantDTO: Decodable {
    var color: String?
    var name: String?
    var imageURL: String?
}

private struct AnalyzeEnvelope: Decodable {
    var analysis: AnalysisDTO
}

private struct AnalysisDTO: Decodable {
    var recommendation: String
    var scores: ScoreDTO
    var summary: String
    var reasonsToBuy: [String]
    var reasonsToSkip: [String]
    var similarItemIds: [String]
    var compatibleItemIds: [String]
    var outfits: [OutfitDTO]
    var newCombinationCount: Int
    var alreadyPossibleCount: Int
    var gap: String?
    var confidence: Double?
    var missing: [String]

    func validated(in wardrobe: [UUID: ClothingItem]) -> PurchaseAnalysis {
        let known = Set(wardrobe.keys)
        let outfits = outfits.compactMap { $0.outfit(known: known) }
        let newCount = outfits.filter { !$0.alreadyPossible }.count
        return PurchaseAnalysis(
            recommendation: PurchaseRecommendation(rawValue: recommendation) ?? .consider,
            uniqueness: scores.uniqueness,
            versatility: scores.versatility,
            style: scores.style,
            gapScore: scores.gap,
            value: scores.value,
            overall: scores.overall,
            summary: summary,
            reasonsToBuy: reasonsToBuy,
            reasonsToSkip: reasonsToSkip,
            similarIDs: similarItemIds.compactMap(UUID.init(uuidString:)).filter(known.contains),
            compatibleIDs: compatibleItemIds.compactMap(UUID.init(uuidString:)).filter(known.contains),
            outfits: outfits,
            newCombinationCount: newCount,
            alreadyPossibleCount: outfits.count - newCount,
            gap: gap,
            confidence: confidence,
            missing: missing
        )
    }
}

private struct ScoreDTO: Decodable {
    var uniqueness: Double?
    var versatility: Double?
    var style: Double?
    var gap: Double?
    var value: Double?
    var overall: Int
}

private struct OutfitDTO: Decodable {
    var name: String
    var itemIds: [String]
    var alreadyPossible: Bool
    var note: String

    func outfit(known: Set<UUID>) -> SuggestedOutfit? {
        let ids = itemIds.compactMap(UUID.init(uuidString:)).filter(known.contains)
        guard !ids.isEmpty else { return nil }
        return SuggestedOutfit(name: name, itemIDs: ids, alreadyPossible: alreadyPossible, note: note)
    }
}

private struct AnalyzeRequest: Encodable {
    var product: ProductPayload
    var similar: [ItemPayload]
    var compatible: [ItemPayload]
    var distribution: DistributionPayload
    var preferences: PreferencePayload
    var budget: String?
    var intent: String?
}

private struct ProductPayload: Encodable {
    var name: String?
    var brand: String?
    var price: Double?
    var currency: String?
    var description: String?
    var category: String?
    var subcategory: String?
    var color: String?
    var material: String?
    var fit: String?
    var silhouette: String?
    var styleTags: [String]
    var formality: String?
    var productURL: String?

    init(_ product: ProspectiveProduct) {
        name = blank(product.name)
        brand = blank(product.brand)
        price = product.price
        currency = blank(product.currency)
        description = blank(product.summary)
        category = product.category?.rawValue
        subcategory = product.subcategory?.rawValue
        color = product.colorName
        material = product.materialName
        fit = product.fitName
        silhouette = blank(product.silhouette)
        styleTags = product.styleTags
        formality = product.formality?.rawValue
        productURL = product.productURL
    }
}

private struct ItemPayload: Encodable {
    var id: String
    var name: String
    var category: String
    var subcategory: String
    var color: String?
    var material: String?
    var fit: String?
    var formality: String?
    var styleTags: [String]
    var wearCount: Int

    init(_ item: ClothingItem) {
        id = item.id.uuidString
        name = item.name
        category = item.category.rawValue
        subcategory = item.subcategory.rawValue
        color = item.primaryColor
        material = item.material
        fit = item.fit
        formality = item.formality?.rawValue
        styleTags = item.styleTags
        wearCount = item.wearCount
    }
}

private struct DistributionPayload: Encodable {
    var categoryCounts: [String: Int]
    var colorCounts: [String: Int]
    var emptyCategories: [String]

    init(_ distribution: WardrobeDistribution) {
        categoryCounts = distribution.categoryCounts
        colorCounts = distribution.colorCounts
        emptyCategories = distribution.emptyCategories
    }
}

private struct PreferencePayload: Encodable {
    var aesthetics: [String]
    var preferredColors: [String]
    var preferredOccasions: [String]

    init(_ profile: UserProfile) {
        aesthetics = profile.aesthetics
        preferredColors = profile.preferredColors
        preferredOccasions = profile.preferredOccasions
    }
}

private func blank(_ value: String?) -> String? {
    let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
}

private extension ClothingCategory {
    init?(advisor raw: String?) {
        switch raw?.lowercased() {
        case "tops", "top": self = .tops
        case "bottoms", "bottom": self = .bottoms
        case "outerwear": self = .outerwear
        case "shoes", "footwear": self = .shoes
        case "accessories", "accessory": self = .accessories
        default: return nil
        }
    }
}
