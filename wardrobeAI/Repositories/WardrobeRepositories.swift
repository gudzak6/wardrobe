import Foundation
import SwiftData

@MainActor
protocol ClothingRepository {
    func fetchAll() throws -> [ClothingItem]
    func upsert(_ item: ClothingItem) throws
    func delete(id: UUID) throws
}

@MainActor
protocol OutfitRepository {
    func fetchAll() throws -> [Outfit]
    func fetchWearEvents() throws -> [WearEvent]
    func save(draft: OutfitDraft, ownerKey: String) throws -> Outfit
    func setFavorite(id: UUID, isFavorite: Bool) throws
    func delete(id: UUID) throws
    func duplicate(id: UUID) throws -> Outfit
    func markWorn(draft: OutfitDraft, ownerKey: String, on date: Date) throws
}

@MainActor
protocol ProfileRepository {
    func fetch() throws -> UserProfile
    func save(_ profile: UserProfile) throws
}

@MainActor
final class SwiftDataClothingRepository: ClothingRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() throws -> [ClothingItem] {
        try context.fetch(FetchDescriptor<ClothingRecord>()).map(\.domain)
    }

    func upsert(_ item: ClothingItem) throws {
        if let record = try record(id: item.id) {
            record.apply(item)
        } else {
            context.insert(record(from: item))
        }
        try context.save()
    }

    func delete(id: UUID) throws {
        guard let record = try record(id: id) else { return }
        context.delete(record)
        try context.save()
    }

    private func record(id: UUID) throws -> ClothingRecord? {
        try context.fetch(FetchDescriptor<ClothingRecord>()).first { $0.id == id }
    }

    private func record(from item: ClothingItem) -> ClothingRecord {
        let record = ClothingRecord(
            id: item.id,
            ownerKey: item.ownerKey,
            name: item.name,
            categoryRaw: item.category.rawValue,
            subcategoryRaw: item.subcategory.rawValue,
            brand: item.brand,
            primaryColor: item.primaryColor,
            secondaryColors: item.secondaryColors,
            pattern: item.pattern,
            material: item.material,
            fit: item.fit,
            styleTags: item.styleTags,
            formalityRaw: item.formality?.rawValue,
            seasonsRaw: item.seasons.map(\.rawValue),
            warmthRaw: item.warmth?.rawValue,
            visualDescription: item.visualDescription,
            imageFilename: item.imageFilename,
            imagePath: item.imagePath,
            purchasePrice: item.purchasePrice,
            purchaseDate: item.purchaseDate,
            statusRaw: item.status.rawValue,
            wearCount: item.wearCount,
            sourceRaw: item.source.rawValue,
            isDemo: item.isDemo,
            createdAt: item.createdAt,
            updatedAt: item.updatedAt
        )
        record.size = item.size
        record.colorFamily = item.colorFamily
        record.colorHex = item.colorHex
        record.texture = item.texture
        record.sleeveLength = item.sleeveLength
        record.collarType = item.collarType
        record.neckline = item.neckline
        record.silhouette = item.silhouette
        record.visibleBranding = item.visibleBranding
        record.layeringRole = item.layeringRole
        record.occasions = item.occasions
        record.compatibleColors = item.compatibleColors
        record.analysisConfidence = item.analysisConfidence
        record.reviewStatus = item.reviewStatus
        record.reviewReasons = item.reviewReasons
        record.originalImage = item.originalImage
        record.processedImage = item.processedImage
        record.thumbnailImage = item.thumbnailImage
        record.inferredFields = item.inferredFields
        record.productURL = item.productURL
        return record
    }
}

@MainActor
final class SwiftDataOutfitRepository: OutfitRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() throws -> [Outfit] {
        try context.fetch(FetchDescriptor<OutfitRecord>()).map(\.domain)
    }

    func fetchWearEvents() throws -> [WearEvent] {
        try context.fetch(FetchDescriptor<WearRecord>()).compactMap { record in
            guard let outfitID = record.outfit?.id else { return nil }
            return WearEvent(id: record.id, ownerKey: record.ownerKey, outfitID: outfitID, wornOn: record.wornOn)
        }
    }

    func save(draft: OutfitDraft, ownerKey: String) throws -> Outfit {
        if let existing = try context.fetch(FetchDescriptor<OutfitRecord>()).first(where: { record in
            record.ownerKey == ownerKey && record.domain.signature == draft.signature
        }) {
            existing.name = draft.name
            existing.occasionRaw = draft.occasion.rawValue
            existing.style = draft.style
            existing.explanation = draft.explanation
            existing.layering = draft.layering
            existing.adjustments = draft.adjustments
            existing.updatedAt = .now
            try context.save()
            return existing.domain
        }

        let now = Date()
        let record = OutfitRecord(
            id: UUID(),
            ownerKey: ownerKey,
            name: draft.name,
            occasionRaw: draft.occasion.rawValue,
            style: draft.style,
            explanation: draft.explanation,
            layering: draft.layering,
            adjustments: draft.adjustments,
            isFavorite: false,
            isDemo: false,
            createdAt: now,
            updatedAt: now
        )
        context.insert(record)
        try attach(draft.pieces, to: record)
        try context.save()
        return record.domain
    }

    func setFavorite(id: UUID, isFavorite: Bool) throws {
        guard let record = try outfit(id: id) else { return }
        record.isFavorite = isFavorite
        record.updatedAt = .now
        try context.save()
    }

    func delete(id: UUID) throws {
        guard let record = try outfit(id: id) else { return }
        context.delete(record)
        try context.save()
    }

    func duplicate(id: UUID) throws -> Outfit {
        guard let record = try outfit(id: id) else { throw RepositoryError.missingOutfit }
        let now = Date()
        let copy = OutfitRecord(
            id: UUID(),
            ownerKey: record.ownerKey,
            name: record.name + " copy",
            occasionRaw: record.occasionRaw,
            style: record.style,
            explanation: record.explanation,
            layering: record.layering,
            adjustments: record.adjustments,
            isFavorite: false,
            isDemo: false,
            createdAt: now,
            updatedAt: now
        )
        context.insert(copy)
        let pieces = record.domain.pieces.map { piece in
            var copyPiece = piece
            copyPiece.id = UUID()
            return copyPiece
        }
        try attach(pieces, to: copy)
        try context.save()
        return copy.domain
    }

    func markWorn(draft: OutfitDraft, ownerKey: String, on date: Date) throws {
        let saved = try save(draft: draft, ownerKey: ownerKey)
        guard let record = try outfit(id: saved.id) else { return }
        let event = WearRecord(id: UUID(), ownerKey: ownerKey, wornOn: date)
        event.outfit = record
        context.insert(event)
        let clothing = try context.fetch(FetchDescriptor<ClothingRecord>())
        let byID = Dictionary(uniqueKeysWithValues: clothing.map { ($0.id, $0) })
        for piece in record.pieces {
            if let item = byID[piece.clothingID] {
                item.wearCount += 1
                item.updatedAt = date
            }
        }
        try context.save()
    }

    private func attach(_ pieces: [OutfitPieceRef], to outfit: OutfitRecord) throws {
        let clothing = try context.fetch(FetchDescriptor<ClothingRecord>())
        let byID = Dictionary(uniqueKeysWithValues: clothing.map { ($0.id, $0) })
        for piece in pieces.sorted(by: { $0.order < $1.order }) {
            let row = OutfitPieceRecord(
                id: piece.id,
                clothingID: piece.itemID,
                itemNameSnapshot: piece.itemName.isEmpty ? (byID[piece.itemID]?.name ?? "Removed piece") : piece.itemName,
                roleRaw: piece.role.rawValue,
                displayOrder: piece.order,
                isLocked: piece.isLocked
            )
            row.outfit = outfit
            row.clothing = byID[piece.itemID]
            context.insert(row)
        }
    }

    private func outfit(id: UUID) throws -> OutfitRecord? {
        try context.fetch(FetchDescriptor<OutfitRecord>()).first { $0.id == id }
    }
}

@MainActor
final class SwiftDataProfileRepository: ProfileRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetch() throws -> UserProfile {
        if let record = try context.fetch(FetchDescriptor<ProfileRecord>()).first {
            return UserProfile(
                id: record.id,
                displayName: record.displayName,
                aesthetics: record.aesthetics,
                preferredColors: record.preferredColors,
                preferredOccasions: record.preferredOccasions,
                createdAt: record.createdAt,
                updatedAt: record.updatedAt
            )
        }
        let profile = UserProfile.empty()
        try save(profile)
        return profile
    }

    func save(_ profile: UserProfile) throws {
        if let record = try context.fetch(FetchDescriptor<ProfileRecord>()).first(where: { $0.id == profile.id }) {
            record.displayName = profile.displayName
            record.aesthetics = profile.aesthetics
            record.preferredColors = profile.preferredColors
            record.preferredOccasions = profile.preferredOccasions
            record.updatedAt = profile.updatedAt
        } else {
            context.insert(ProfileRecord(
                id: profile.id,
                displayName: profile.displayName,
                aesthetics: profile.aesthetics,
                preferredColors: profile.preferredColors,
                preferredOccasions: profile.preferredOccasions,
                createdAt: profile.createdAt,
                updatedAt: profile.updatedAt
            ))
        }
        try context.save()
    }
}

@MainActor
protocol DailyEditRepository {
    func fetch(userID: String, ownerKey: String, day: String, occasion: Occasion) throws -> DailyRecommendations?
    func save(_ edit: DailyRecommendations) throws
    func pruneBefore(day: String) throws
    func signals(ownerKey: String, limit: Int) throws -> [StyleSignal]
    func record(_ signal: StyleSignal, ownerKey: String, lookID: UUID) throws
    func removeSignals(ownerKey: String, lookID: UUID, kinds: Set<FeedbackKind>) throws
}

@MainActor
final class SwiftDataDailyEditRepository: DailyEditRepository {
    private let context: ModelContext
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(context: ModelContext) {
        self.context = context
    }

    func fetch(userID: String, ownerKey: String, day: String, occasion: Occasion) throws -> DailyRecommendations? {
        let occasionRaw = occasion.rawValue
        var descriptor = FetchDescriptor<DailyRecommendationRecord>(predicate: #Predicate { record in
            record.ownerKey == ownerKey && record.day == day && record.occasionRaw == occasionRaw
        })
        descriptor.sortBy = [SortDescriptor(\.generatedAt, order: .reverse)]
        let records = try context.fetch(descriptor)
        guard let record = records.first(where: { $0.userID == userID }) ?? records.first else { return nil }
        return try? decoder.decode(DailyRecommendations.self, from: record.payload)
    }

    func save(_ edit: DailyRecommendations) throws {
        let ownerKey = edit.ownerKey
        let day = edit.day
        let occasionRaw = edit.occasion.rawValue
        let existing = try context.fetch(FetchDescriptor<DailyRecommendationRecord>(predicate: #Predicate { record in
            record.ownerKey == ownerKey && record.day == day && record.occasionRaw == occasionRaw
        }))
        let payload = try encoder.encode(edit)
        if let record = existing.first {
            record.userID = edit.userID
            record.sourceRaw = edit.source.rawValue
            record.wardrobeVersion = edit.wardrobeVersion
            record.generatedAt = edit.generatedAt
            record.payload = payload
            for extra in existing.dropFirst() { context.delete(extra) }
        } else {
            context.insert(DailyRecommendationRecord(
                id: UUID(),
                userID: edit.userID,
                ownerKey: edit.ownerKey,
                day: edit.day,
                occasionRaw: occasionRaw,
                sourceRaw: edit.source.rawValue,
                wardrobeVersion: edit.wardrobeVersion,
                generatedAt: edit.generatedAt,
                payload: payload
            ))
        }
        try context.save()
    }

    func pruneBefore(day: String) throws {
        let stale = try context.fetch(FetchDescriptor<DailyRecommendationRecord>(predicate: #Predicate { $0.day < day }))
        guard !stale.isEmpty else { return }
        for record in stale { context.delete(record) }
        try context.save()
    }

    func signals(ownerKey: String, limit: Int) throws -> [StyleSignal] {
        var descriptor = FetchDescriptor<FeedbackRecord>(predicate: #Predicate { $0.ownerKey == ownerKey })
        descriptor.sortBy = [SortDescriptor(\.createdAt, order: .reverse)]
        descriptor.fetchLimit = limit
        return try context.fetch(descriptor).compactMap { record in
            guard let kind = FeedbackKind(rawValue: record.kindRaw) else { return nil }
            return StyleSignal(
                kind: kind,
                lookName: record.lookName,
                itemIDs: record.itemIDs.compactMap(UUID.init(uuidString:)),
                colors: record.colors,
                styleTags: record.styleTags,
                createdAt: record.createdAt
            )
        }
    }

    func record(_ signal: StyleSignal, ownerKey: String, lookID: UUID) throws {
        let record = FeedbackRecord(
            id: UUID(),
            ownerKey: ownerKey,
            outfitID: lookID,
            kindRaw: signal.kind.rawValue,
            reason: nil,
            createdAt: signal.createdAt
        )
        record.lookName = signal.lookName
        record.itemIDs = signal.itemIDs.map(\.uuidString)
        record.colors = signal.colors
        record.styleTags = signal.styleTags
        context.insert(record)
        try context.save()
    }

    func removeSignals(ownerKey: String, lookID: UUID, kinds: Set<FeedbackKind>) throws {
        let raws = kinds.map(\.rawValue)
        let records = try context.fetch(FetchDescriptor<FeedbackRecord>(predicate: #Predicate { record in
            record.ownerKey == ownerKey && record.outfitID == lookID
        }))
        for record in records where raws.contains(record.kindRaw) {
            context.delete(record)
        }
        try context.save()
    }
}

enum RepositoryError: Error {
    case missingOutfit
}
