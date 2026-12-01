import Foundation
import SwiftData

@Model
final class ClothingRecord {
    var id: UUID
    var ownerKey: String
    var name: String
    var categoryRaw: String
    var subcategoryRaw: String
    var brand: String?
    var primaryColor: String?
    var secondaryColors: [String]
    var pattern: String?
    var material: String?
    var fit: String?
    var styleTags: [String]
    var formalityRaw: String?
    var seasonsRaw: [String]
    var warmthRaw: String?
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
    var analysisSource: String? = nil
    var imageFilename: String?
    var imagePath: String?
    var purchasePrice: Double?
    var purchaseDate: Date?
    var productURL: String? = nil
    var statusRaw: String
    var wearCount: Int
    var sourceRaw: String
    var isDemo: Bool
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .nullify, inverse: \OutfitPieceRecord.clothing)
    var pieceLinks: [OutfitPieceRecord] = []

    init(
        id: UUID,
        ownerKey: String,
        name: String,
        categoryRaw: String,
        subcategoryRaw: String,
        brand: String?,
        primaryColor: String?,
        secondaryColors: [String],
        pattern: String?,
        material: String?,
        fit: String?,
        styleTags: [String],
        formalityRaw: String?,
        seasonsRaw: [String],
        warmthRaw: String?,
        visualDescription: String?,
        imageFilename: String?,
        imagePath: String?,
        purchasePrice: Double?,
        purchaseDate: Date?,
        statusRaw: String,
        wearCount: Int,
        sourceRaw: String,
        isDemo: Bool,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.ownerKey = ownerKey
        self.name = name
        self.categoryRaw = categoryRaw
        self.subcategoryRaw = subcategoryRaw
        self.brand = brand
        self.primaryColor = primaryColor
        self.secondaryColors = secondaryColors
        self.pattern = pattern
        self.material = material
        self.fit = fit
        self.styleTags = styleTags
        self.formalityRaw = formalityRaw
        self.seasonsRaw = seasonsRaw
        self.warmthRaw = warmthRaw
        self.visualDescription = visualDescription
        self.imageFilename = imageFilename
        self.imagePath = imagePath
        self.purchasePrice = purchasePrice
        self.purchaseDate = purchaseDate
        self.statusRaw = statusRaw
        self.wearCount = wearCount
        self.sourceRaw = sourceRaw
        self.isDemo = isDemo
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.pieceLinks = []
    }
}

@Model
final class OutfitRecord {
    var id: UUID
    var ownerKey: String
    var name: String
    var occasionRaw: String
    var style: String
    var explanation: String
    var layering: String?
    var adjustments: String?
    var isFavorite: Bool
    var isDemo: Bool
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \OutfitPieceRecord.outfit)
    var pieces: [OutfitPieceRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \WearRecord.outfit)
    var wearEvents: [WearRecord] = []

    init(
        id: UUID,
        ownerKey: String,
        name: String,
        occasionRaw: String,
        style: String,
        explanation: String,
        layering: String?,
        adjustments: String?,
        isFavorite: Bool,
        isDemo: Bool,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.ownerKey = ownerKey
        self.name = name
        self.occasionRaw = occasionRaw
        self.style = style
        self.explanation = explanation
        self.layering = layering
        self.adjustments = adjustments
        self.isFavorite = isFavorite
        self.isDemo = isDemo
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.pieces = []
        self.wearEvents = []
    }
}

@Model
final class OutfitPieceRecord {
    var id: UUID
    var clothingID: UUID
    var itemNameSnapshot: String
    var roleRaw: String
    var displayOrder: Int
    var isLocked: Bool
    var outfit: OutfitRecord?
    var clothing: ClothingRecord?

    init(
        id: UUID,
        clothingID: UUID,
        itemNameSnapshot: String,
        roleRaw: String,
        displayOrder: Int,
        isLocked: Bool
    ) {
        self.id = id
        self.clothingID = clothingID
        self.itemNameSnapshot = itemNameSnapshot
        self.roleRaw = roleRaw
        self.displayOrder = displayOrder
        self.isLocked = isLocked
    }
}

@Model
final class WearRecord {
    var id: UUID
    var ownerKey: String
    var wornOn: Date
    var outfit: OutfitRecord?

    init(id: UUID, ownerKey: String, wornOn: Date) {
        self.id = id
        self.ownerKey = ownerKey
        self.wornOn = wornOn
    }
}

@Model
final class PurchaseRecord {
    var id: UUID
    var ownerKey: String
    var clothingID: UUID?
    var productName: String
    var brand: String?
    var retailer: String?
    var productURL: String?
    var price: Double?
    var purchasedOn: Date?
    var statusRaw: String
    var imagePath: String?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID,
        ownerKey: String,
        clothingID: UUID?,
        productName: String,
        brand: String?,
        retailer: String?,
        productURL: String?,
        price: Double?,
        purchasedOn: Date?,
        statusRaw: String,
        imagePath: String?,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.ownerKey = ownerKey
        self.clothingID = clothingID
        self.productName = productName
        self.brand = brand
        self.retailer = retailer
        self.productURL = productURL
        self.price = price
        self.purchasedOn = purchasedOn
        self.statusRaw = statusRaw
        self.imagePath = imagePath
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class FeedbackRecord {
    var id: UUID
    var ownerKey: String
    var outfitID: UUID
    var kindRaw: String
    var reason: String?
    var createdAt: Date
    var lookName: String = ""
    var itemIDs: [String] = []
    var colors: [String] = []
    var styleTags: [String] = []

    init(id: UUID, ownerKey: String, outfitID: UUID, kindRaw: String, reason: String?, createdAt: Date) {
        self.id = id
        self.ownerKey = ownerKey
        self.outfitID = outfitID
        self.kindRaw = kindRaw
        self.reason = reason
        self.createdAt = createdAt
    }
}

@Model
final class DailyRecommendationRecord {
    var id: UUID
    var userID: String
    var ownerKey: String
    var day: String
    var occasionRaw: String
    var sourceRaw: String
    var wardrobeVersion: String
    var generatedAt: Date
    var payload: Data

    init(
        id: UUID,
        userID: String,
        ownerKey: String,
        day: String,
        occasionRaw: String,
        sourceRaw: String,
        wardrobeVersion: String,
        generatedAt: Date,
        payload: Data
    ) {
        self.id = id
        self.userID = userID
        self.ownerKey = ownerKey
        self.day = day
        self.occasionRaw = occasionRaw
        self.sourceRaw = sourceRaw
        self.wardrobeVersion = wardrobeVersion
        self.generatedAt = generatedAt
        self.payload = payload
    }
}

@Model
final class ProfileRecord {
    var id: UUID
    var displayName: String
    var aesthetics: [String]
    var preferredColors: [String]
    var preferredOccasions: [String]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID,
        displayName: String,
        aesthetics: [String],
        preferredColors: [String],
        preferredOccasions: [String],
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.displayName = displayName
        self.aesthetics = aesthetics
        self.preferredColors = preferredColors
        self.preferredOccasions = preferredOccasions
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension ClothingRecord {
    func apply(_ item: ClothingItem) {
        ownerKey = item.ownerKey
        name = item.name
        categoryRaw = item.category.rawValue
        subcategoryRaw = item.subcategory.rawValue
        brand = item.brand
        primaryColor = item.primaryColor
        secondaryColors = item.secondaryColors
        pattern = item.pattern
        material = item.material
        fit = item.fit
        styleTags = item.styleTags
        formalityRaw = item.formality?.rawValue
        seasonsRaw = item.seasons.map(\.rawValue)
        warmthRaw = item.warmth?.rawValue
        visualDescription = item.visualDescription
        size = item.size
        colorFamily = item.colorFamily
        colorHex = item.colorHex
        texture = item.texture
        sleeveLength = item.sleeveLength
        collarType = item.collarType
        neckline = item.neckline
        silhouette = item.silhouette
        visibleBranding = item.visibleBranding
        layeringRole = item.layeringRole
        occasions = item.occasions
        compatibleColors = item.compatibleColors
        analysisConfidence = item.analysisConfidence
        reviewStatus = item.reviewStatus
        reviewReasons = item.reviewReasons
        originalImage = item.originalImage
        processedImage = item.processedImage
        thumbnailImage = item.thumbnailImage
        inferredFields = item.inferredFields
        imageFilename = item.imageFilename
        imagePath = item.imagePath
        purchasePrice = item.purchasePrice
        purchaseDate = item.purchaseDate
        productURL = item.productURL
        statusRaw = item.status.rawValue
        wearCount = item.wearCount
        sourceRaw = item.source.rawValue
        isDemo = item.isDemo
        createdAt = item.createdAt
        updatedAt = item.updatedAt
    }

    var domain: ClothingItem {
        ClothingItem(
            id: id,
            ownerKey: ownerKey,
            name: name,
            category: ClothingCategory(rawValue: categoryRaw) ?? .tops,
            subcategory: ClothingSubcategory(rawValue: subcategoryRaw) ?? .other,
            brand: brand,
            primaryColor: primaryColor,
            secondaryColors: secondaryColors,
            pattern: pattern,
            material: material,
            fit: fit,
            styleTags: styleTags,
            formality: formalityRaw.flatMap(Formality.init(rawValue:)),
            seasons: seasonsRaw.compactMap(Season.init(rawValue:)),
            warmth: warmthRaw.flatMap(Warmth.init(rawValue:)),
            visualDescription: visualDescription,
            size: size,
            colorFamily: colorFamily,
            colorHex: colorHex,
            texture: texture,
            sleeveLength: sleeveLength,
            collarType: collarType,
            neckline: neckline,
            silhouette: silhouette,
            visibleBranding: visibleBranding,
            layeringRole: layeringRole,
            occasions: occasions,
            compatibleColors: compatibleColors,
            analysisConfidence: analysisConfidence,
            reviewStatus: reviewStatus,
            reviewReasons: reviewReasons,
            originalImage: originalImage,
            processedImage: processedImage,
            thumbnailImage: thumbnailImage,
            inferredFields: inferredFields,
            imageFilename: imageFilename,
            imagePath: imagePath,
            purchasePrice: purchasePrice,
            purchaseDate: purchaseDate,
            productURL: productURL,
            status: ClothingStatus(rawValue: statusRaw) ?? .active,
            wearCount: wearCount,
            source: ClothingSource(rawValue: sourceRaw) ?? .manual,
            isDemo: isDemo,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

extension OutfitRecord {
    var domain: Outfit {
        let ordered = pieces.sorted { $0.displayOrder < $1.displayOrder }
        return Outfit(
            id: id,
            ownerKey: ownerKey,
            name: name,
            occasion: Occasion(rawValue: occasionRaw) ?? .everyday,
            style: style,
            explanation: explanation,
            layering: layering,
            adjustments: adjustments,
            isFavorite: isFavorite,
            isDemo: isDemo,
            pieces: ordered.map { piece in
                OutfitPieceRef(
                    id: piece.id,
                    itemID: piece.clothingID,
                    role: ClothingRole(rawValue: piece.roleRaw) ?? .top,
                    order: piece.displayOrder,
                    isLocked: piece.isLocked,
                    itemName: piece.itemNameSnapshot
                )
            },
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

enum Persistence {
    static let schema = Schema([
        ClothingRecord.self,
        OutfitRecord.self,
        OutfitPieceRecord.self,
        WearRecord.self,
        PurchaseRecord.self,
        FeedbackRecord.self,
        ProfileRecord.self,
        DailyRecommendationRecord.self
    ])

    static func makeContainer() -> ModelContainer {
        let support = URL.applicationSupportDirectory.appending(path: "Rotation", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            let storeURL = support.appending(path: "Rotation.store")
            let configuration = ModelConfiguration(schema: schema, url: storeURL)
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not create the wardrobe store: \(error)")
        }
    }
}
