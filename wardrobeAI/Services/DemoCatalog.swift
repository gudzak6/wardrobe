import Foundation

struct CatalogFile: Codable, Equatable {
    var items: [CatalogItem]
    var outfits: [CatalogOutfit]
}

struct CatalogItem: Codable, Identifiable, Equatable {
    var id: UUID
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
    var summary: String?
    var imageFilename: String
    var wearCount: Int
    var sortIndex: Int

    func makeRecord(baseDate: Date) -> ClothingItem {
        let created = baseDate.addingTimeInterval(Double(sortIndex) * 3600)
        return ClothingItem(
            id: id,
            ownerKey: OwnerKey.demo,
            name: name,
            category: category,
            subcategory: subcategory,
            brand: brand,
            primaryColor: primaryColor,
            secondaryColors: secondaryColors,
            pattern: pattern,
            material: material,
            fit: fit,
            styleTags: styleTags,
            formality: formality,
            seasons: seasons,
            warmth: warmth,
            visualDescription: summary,
            imageFilename: imageFilename,
            imagePath: nil,
            purchasePrice: nil,
            purchaseDate: nil,
            status: .active,
            wearCount: wearCount,
            source: .demo,
            isDemo: true,
            createdAt: created,
            updatedAt: created
        )
    }
}

struct CatalogOutfit: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var occasion: Occasion
    var style: String
    var explanation: String
    var layering: String?
    var adjustments: String?
    var pieces: [CatalogPiece]

    func draft(named wardrobe: [ClothingItem]) -> OutfitDraft {
        let names = Dictionary(uniqueKeysWithValues: wardrobe.map { ($0.id, $0.name) })
        return OutfitDraft(
            id: id,
            name: name,
            occasion: occasion,
            style: style,
            explanation: explanation,
            layering: layering,
            adjustments: adjustments,
            pieces: pieces.sorted { $0.order < $1.order }.map { piece in
                OutfitPieceRef(
                    id: piece.id,
                    itemID: piece.itemID,
                    role: piece.role,
                    order: piece.order,
                    isLocked: false,
                    itemName: names[piece.itemID] ?? ""
                )
            },
            missingCategories: [],
            isCurated: true
        )
    }
}

struct CatalogPiece: Codable, Identifiable, Equatable {
    var id: UUID
    var itemID: UUID
    var role: ClothingRole
    var order: Int
}

enum DemoCatalog {
    private final class Anchor {}

    static func load(bundle: Bundle = .main) throws -> CatalogFile {
        if let url = locate(in: bundle) ?? locate(in: Bundle(for: Anchor.self)) {
            let data = try Data(contentsOf: url)
            return try decode(data)
        }
        throw CatalogError.missingFile
    }

    static func decode(_ data: Data) throws -> CatalogFile {
        let decoder = JSONDecoder()
        return try decoder.decode(CatalogFile.self, from: data)
    }

    private static func locate(in bundle: Bundle) -> URL? {
        let directories = ["Resources/Demo", "Demo", nil as String?]
        for directory in directories {
            if let directory, let url = bundle.url(forResource: "catalog", withExtension: "json", subdirectory: directory) {
                return url
            }
            if directory == nil, let url = bundle.url(forResource: "catalog", withExtension: "json") {
                return url
            }
        }
        return nil
    }
}

enum CatalogError: Error {
    case missingFile
}

enum BundleImages {
    static func url(for filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        let ns = filename as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension.isEmpty ? "jpeg" : ns.pathExtension
        let directories = [
            "Wardrobe/stock",
            "Resources/Wardrobe/stock",
            "Wardrobe/processed",
            "Wardrobe/thumbnails",
            "Resources/Wardrobe/processed",
            "Resources/Wardrobe/thumbnails",
            "closet",
            "Resources/closet",
            nil as String?,
        ]
        for directory in directories {
            if let directory, let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: directory) {
                return url
            }
            if directory == nil, let url = Bundle.main.url(forResource: base, withExtension: ext) {
                return url
            }
        }
        return nil
    }
}
