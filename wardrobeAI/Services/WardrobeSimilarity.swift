import Foundation

struct SimilarityMatch: Equatable, Identifiable {
    var itemID: UUID
    var score: Double
    var matchingAttributes: [String]

    var id: UUID { itemID }
}

struct WardrobeDistribution: Equatable {
    var categoryCounts: [String: Int]
    var colorCounts: [String: Int]
    var emptyCategories: [String]
}

enum WardrobeSimilarity {
    static let categoryWeight = 0.15
    static let subcategoryWeight = 0.15
    static let colorWeight = 0.25
    static let fitWeight = 0.20
    static let formalityWeight = 0.09
    static let styleWeight = 0.06
    static let materialWeight = 0.10

    static func similar(to product: ProspectiveProduct, in wardrobe: [ClothingItem], limit: Int = 5) -> [SimilarityMatch] {
        guard let category = product.category else { return [] }
        return wardrobe
            .filter { $0.status == .active && $0.category == category }
            .map { item in
                let judged = judge(product, item)
                return SimilarityMatch(itemID: item.id, score: judged.score, matchingAttributes: judged.attributes)
            }
            .filter { $0.score > 0 }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                let left = wardrobe.first { $0.id == lhs.itemID }?.name ?? ""
                let right = wardrobe.first { $0.id == rhs.itemID }?.name ?? ""
                if left != right { return left.localizedCaseInsensitiveCompare(right) == .orderedAscending }
                return lhs.itemID.uuidString < rhs.itemID.uuidString
            }
            .prefix(limit)
            .map { $0 }
    }

    static func compatible(
        to product: ProspectiveProduct,
        in wardrobe: [ClothingItem],
        excluding: Set<UUID> = [],
        limit: Int = 8
    ) -> [ClothingItem] {
        guard let category = product.category else { return [] }
        let roles = complements(of: category)
        var chosen: [ClothingItem] = []
        for role in roles {
            let ranked = wardrobe
                .filter { $0.status == .active && $0.category == role && !excluding.contains($0.id) && rank($0, with: product) > 0 }
                .sorted { rank($0, with: product) > rank($1, with: product) }
            chosen.append(contentsOf: ranked.prefix(3))
        }
        return Array(chosen.prefix(limit))
    }

    static func distribution(_ wardrobe: [ClothingItem]) -> WardrobeDistribution {
        let active = wardrobe.filter { $0.status == .active }
        var categories: [String: Int] = [:]
        var colors: [String: Int] = [:]
        for item in active {
            categories[item.category.rawValue, default: 0] += 1
            if let family = ColorMatch.family(item.primaryColor) {
                colors[family, default: 0] += 1
            }
        }
        let empty = ClothingCategory.allCases
            .map(\.rawValue)
            .filter { categories[$0, default: 0] == 0 }
        return WardrobeDistribution(categoryCounts: categories, colorCounts: colors, emptyCategories: empty)
    }

    private static func judge(_ product: ProspectiveProduct, _ item: ClothingItem) -> (score: Double, attributes: [String]) {
        var score = categoryWeight
        var attributes = ["Category"]
        if let subcategory = product.subcategory, subcategory != .other, item.subcategory == subcategory {
            score += subcategoryWeight
            attributes.append("Subcategory")
        }
        if ColorMatch.same(product.colorName, item.primaryColor) {
            score += colorWeight
            attributes.append("Color")
        }
        if sameText(product.fitName, item.fit) {
            score += fitWeight
            attributes.append("Fit")
        }
        if let formality = product.formality, item.formality == formality {
            score += formalityWeight
            attributes.append("Formality")
        }
        let tags = Set(product.styleTags.map { $0.lowercased() })
        if !tags.isEmpty && !tags.isDisjoint(with: Set(item.styleTags.map { $0.lowercased() })) {
            score += styleWeight
            attributes.append("Style")
        }
        if sameText(product.materialName, item.material) {
            score += materialWeight
            attributes.append("Material")
        }
        return (score, attributes)
    }

    private static func rank(_ item: ClothingItem, with product: ProspectiveProduct) -> Int {
        var score = 0
        if let wanted = product.formality, let owned = item.formality {
            let distance = abs(wanted.rank - owned.rank)
            if distance == 0 { score += 2 }
            else if distance == 1 { score += 1 }
        }
        if let color = product.colorName, let family = ColorMatch.family(color) {
            if ColorMatch.same(color, item.primaryColor) {
                score += 1
            } else if let itemFamily = ColorMatch.family(item.primaryColor),
                      ColorMatch.neutrals.contains(family),
                      ColorMatch.neutrals.contains(itemFamily) {
                score += 1
            }
        }
        return score
    }

    private static func complements(of category: ClothingCategory) -> [ClothingCategory] {
        switch category {
        case .tops: [.bottoms, .shoes, .outerwear]
        case .bottoms: [.tops, .shoes, .outerwear]
        case .outerwear: [.tops, .bottoms, .shoes]
        case .shoes: [.tops, .bottoms, .outerwear]
        case .accessories: [.tops, .bottoms, .shoes]
        }
    }

    private static func sameText(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let left = token(lhs), let right = token(rhs) else { return false }
        return left == right || left.contains(right) || right.contains(left)
    }

    private static func token(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum ColorMatch {
    static let neutrals: Set<String> = ["black", "white", "gray", "beige", "blue"]

    static func family(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.lowercased()
        let aliases = [
            ("navy", "blue"), ("indigo", "blue"), ("cobalt", "blue"), ("rinse", "blue"),
            ("dark wash", "blue"), ("light wash", "blue"), ("medium wash", "blue"),
            ("grey", "gray"), ("charcoal", "gray"), ("silver", "gray"),
            ("cream", "beige"), ("tan", "beige"), ("khaki", "beige"), ("sand", "beige"), ("camel", "beige"), ("ecru", "beige"),
            ("ivory", "white"), ("off-white", "white"), ("off white", "white"),
            ("burgundy", "red"), ("maroon", "red"), ("wine", "red"),
            ("olive", "green"), ("forest", "green")
        ]
        for (needle, family) in aliases where value.contains(needle) { return family }
        let basics = ["black", "white", "blue", "gray", "beige", "brown", "green", "red", "pink", "yellow", "orange", "purple"]
        return basics.first { value.contains($0) }
    }

    static func same(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let left = family(lhs), let right = family(rhs) else { return false }
        return left == right
    }
}
