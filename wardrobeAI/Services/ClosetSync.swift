import Auth
import Foundation
import PostgREST
import Storage
import Supabase
import SwiftData

/// Copies the signed-in closet to Postgres and Storage. Demo clothes stay on the phone.
@MainActor
enum ClosetSync {
    private static let bucket = "clothing"

    static func reconcile(context: ModelContext, images: ImageStore) async -> Bool {
        guard let client = RotationSupabase.client, let userID = await userID(client) else { return false }
        let clothingChanged = await reconcileClothing(context: context, images: images, client: client, userID: userID)
        let outfitsChanged = await reconcileOutfits(context: context, images: images, client: client, userID: userID)
        return clothingChanged || outfitsChanged
    }

    static func push(item: ClothingItem, images: ImageStore) async {
        guard !item.isDemo, item.ownerKey == OwnerKey.local else { return }
        guard let client = RotationSupabase.client, let userID = await userID(client) else { return }
        await upload(item, images: images, client: client, userID: userID)
    }

    static func push(outfit: Outfit, context: ModelContext, images: ImageStore) async {
        guard !outfit.isDemo, outfit.ownerKey == OwnerKey.local else { return }
        guard let client = RotationSupabase.client, let userID = await userID(client) else { return }
        let clothing = (try? context.fetch(FetchDescriptor<ClothingRecord>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: clothing.map { ($0.id, $0) })
        for piece in outfit.pieces {
            guard let record = byID[piece.itemID], record.ownerKey == OwnerKey.local, !record.isDemo else { return }
            await upload(record.domain, images: images, client: client, userID: userID)
        }
        await upload(outfit, userID: userID, client: client)
    }

    static func removeClothing(id: UUID) async {
        guard let client = RotationSupabase.client, let userID = await userID(client) else { return }
        _ = try? await client.storage.from(bucket).remove(paths: [objectPath(userID: userID, clothingID: id)])
        _ = try? await client.from("clothing_items").delete().eq("id", value: id.uuidString).execute()
    }

    /// Stores the timezone, weather, and styling context the morning job needs. Clothing photos are not uploaded here.
    static func syncDailyContext(profile: UserProfile, weather: WeatherContext, history: PersonalizationPayload) async {
        guard let client = RotationSupabase.client, let userID = await userID(client) else { return }
        let row = DailyContextWrite(
            id: userID,
            displayName: profile.displayName,
            timezone: TimeZone.current.identifier,
            lastActiveAt: ClosetSyncTimestamp.string(from: .now),
            context: DailyStylingContext(
                weather: DailyWeatherWrite(weather),
                preferences: DailyPreferenceContext(
                    aesthetics: profile.aesthetics,
                    preferredColors: profile.preferredColors,
                    preferredOccasions: profile.preferredOccasions
                ),
                history: history,
                observedAt: ClosetSyncTimestamp.string(from: .now)
            )
        )
        _ = try? await client.from("profiles").upsert(row, returning: .minimal).execute()
    }

    static func removeOutfit(id: UUID) async {
        guard let client = RotationSupabase.client, await userID(client) != nil else { return }
        _ = try? await client.from("outfits").delete().eq("id", value: id.uuidString).execute()
    }

    private static func reconcileClothing(context: ModelContext, images: ImageStore, client: SupabaseClient, userID: UUID) async -> Bool {
        let remote = (try? await client.from("clothing_items").select().execute().value as [ClothingRow]) ?? []
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let local = ((try? context.fetch(FetchDescriptor<ClothingRecord>())) ?? []).filter { $0.ownerKey == OwnerKey.local && !$0.isDemo }
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let repository = SwiftDataClothingRepository(context: context)
        var changed = false

        for record in local {
            if let row = remoteByID[record.id], let remoteUpdated = timestamp(row.updated_at), remoteUpdated > record.updatedAt {
                if let merged = await merged(row, into: record.domain, images: images, client: client) {
                    try? repository.upsert(merged)
                    changed = true
                }
            } else if remoteByID[record.id] == nil || (timestamp(remoteByID[record.id]?.updated_at) ?? .distantPast) < record.updatedAt {
                let row = remoteByID[record.id]
                let remoteHasImage = row?.display_image_path != nil || row?.original_image_path != nil
                await upload(
                    record.domain,
                    images: images,
                    client: client,
                    userID: userID,
                    replaceImage: record.imagePath != nil || !remoteHasImage
                )
            }
        }

        for row in remote where localByID[row.id] == nil {
            if let created = await merged(row, into: nil, images: images, client: client) {
                try? repository.upsert(created)
                changed = true
            }
        }
        return changed
    }

    private static func reconcileOutfits(context: ModelContext, images: ImageStore, client: SupabaseClient, userID: UUID) async -> Bool {
        let remote = (try? await client.from("outfits").select().execute().value as [OutfitRow]) ?? []
        let pieces = (try? await client.from("outfit_items").select().execute().value as [OutfitItemRow]) ?? []
        let piecesByOutfit = Dictionary(grouping: pieces, by: \.outfit_id)
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let local = ((try? context.fetch(FetchDescriptor<OutfitRecord>())) ?? []).filter { $0.ownerKey == OwnerKey.local && !$0.isDemo }
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        var changed = false

        for record in local {
            let outfit = record.domain
            if let row = remoteByID[record.id], let remoteUpdated = timestamp(row.updated_at), remoteUpdated > record.updatedAt {
                if write(row, pieces: piecesByOutfit[row.id] ?? [], context: context) {
                    changed = true
                }
            } else if remoteByID[record.id] == nil || (timestamp(remoteByID[record.id]?.updated_at) ?? .distantPast) < record.updatedAt {
                await push(outfit: outfit, context: context, images: images)
            }
        }

        for row in remote where localByID[row.id] == nil {
            if write(row, pieces: piecesByOutfit[row.id] ?? [], context: context) {
                changed = true
            }
        }
        return changed
    }

    private static func upload(_ item: ClothingItem, images: ImageStore, client: SupabaseClient, userID: UUID, replaceImage: Bool = true) async {
        let path = objectPath(userID: userID, clothingID: item.id)
        var storedPath: String?
        if replaceImage, let data = jpegData(for: item, images: images) {
            do {
                _ = try await client.storage.from(bucket).upload(
                    path,
                    data: data,
                    options: FileOptions(contentType: "image/jpeg", upsert: true)
                )
                storedPath = path
            } catch {
                storedPath = nil
            }
        }
        let row = ClothingWrite(item: item, userID: userID, imagePath: storedPath)
        _ = try? await client.from("clothing_items").upsert(row, returning: .minimal).execute()
    }

    private static func upload(_ outfit: Outfit, userID: UUID, client: SupabaseClient) async {
        let row = OutfitRow(outfit: outfit, userID: userID)
        do {
            try await client.from("outfits").upsert(row, returning: .minimal).execute()
            try await client.from("outfit_items").delete().eq("outfit_id", value: outfit.id.uuidString).execute()
            let pieces = outfit.pieces.enumerated().map { index, piece in
                OutfitItemRow(piece: piece, outfitID: outfit.id, order: index)
            }
            if !pieces.isEmpty {
                try await client.from("outfit_items").insert(pieces, returning: .minimal).execute()
            }
        } catch {
            return
        }
    }

    private static func merged(_ row: ClothingRow, into local: ClothingItem?, images: ImageStore, client: SupabaseClient) async -> ClothingItem? {
        guard let category = ClothingCategory(rawValue: row.category) else { return nil }
        var item = local ?? ClothingItem.draft(source: .library)
        let wearCount = local?.wearCount ?? 0
        let filename = local?.imageFilename
        let localImage = local?.imagePath
        let productURL = local?.productURL
        item.id = row.id
        item.ownerKey = OwnerKey.local
        item.isDemo = false
        item.name = row.name
        item.category = category
        item.subcategory = ClothingSubcategory(rawValue: row.subcategory ?? "")
            ?? ClothingSubcategory.options(for: category).first
            ?? .other
        item.brand = blank(row.brand)
        item.primaryColor = blank(row.primary_color)
        item.secondaryColors = row.secondary_colors
        item.pattern = blank(row.pattern)
        item.material = blank(row.material)
        item.fit = blank(row.fit)
        item.styleTags = row.style_tags
        item.formality = row.formality.flatMap(Formality.init(rawValue:))
        item.seasons = row.seasons.compactMap(Season.init(rawValue:))
        item.warmth = row.warmth.flatMap(Warmth.init(rawValue:))
        item.texture = blank(row.texture)
        item.silhouette = blank(row.silhouette)
        item.layeringRole = blank(row.layering_role)
        item.compatibleColors = row.compatible_colors ?? item.compatibleColors
        item.visualDescription = blank(row.description)
        item.purchasePrice = row.purchase_price
        item.purchaseDate = row.purchase_date.flatMap { dayFormatter.date(from: $0) }
        item.status = ClothingStatus(rawValue: row.status) ?? .active
        item.wearCount = wearCount
        item.imageFilename = filename
        item.imagePath = localImage
        item.productURL = productURL
        item.source = local?.source ?? .library
        item.createdAt = timestamp(row.created_at) ?? item.createdAt
        item.updatedAt = timestamp(row.updated_at) ?? item.updatedAt
        if item.imagePath == nil, BundleImages.url(for: item.imageFilename) == nil {
            let remotePath = row.display_image_path ?? row.original_image_path
            if let remotePath, let data = try? await client.storage.from(bucket).download(path: remotePath) {
                item.imagePath = try? images.saveDownsampledJPEG(data)
            }
        }
        return item
    }

    @discardableResult
    private static func write(_ row: OutfitRow, pieces: [OutfitItemRow], context: ModelContext) -> Bool {
        guard let occasion = Occasion(rawValue: row.occasion) else { return false }
        let usable = pieces.filter { $0.clothing_item_id != nil }.sorted { $0.display_order < $1.display_order }
        guard !usable.isEmpty else { return false }
        let records = (try? context.fetch(FetchDescriptor<OutfitRecord>())) ?? []
        let record: OutfitRecord
        if let existing = records.first(where: { $0.id == row.id }) {
            record = existing
        } else {
            record = OutfitRecord(
                id: row.id,
                ownerKey: OwnerKey.local,
                name: row.name,
                occasionRaw: occasion.rawValue,
                style: row.style,
                explanation: row.explanation,
                layering: row.layering,
                adjustments: row.adjustments,
                isFavorite: row.is_favorite,
                isDemo: false,
                createdAt: timestamp(row.created_at) ?? .now,
                updatedAt: timestamp(row.updated_at) ?? .now
            )
            context.insert(record)
        }
        record.name = row.name
        record.occasionRaw = occasion.rawValue
        record.style = row.style
        record.explanation = row.explanation
        record.layering = row.layering
        record.adjustments = row.adjustments
        record.isFavorite = row.is_favorite
        record.updatedAt = timestamp(row.updated_at) ?? .now
        let clothing = (try? context.fetch(FetchDescriptor<ClothingRecord>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: clothing.map { ($0.id, $0) })
        for piece in Array(record.pieces) {
            context.delete(piece)
        }
        for (index, piece) in usable.enumerated() {
            guard let clothingID = piece.clothing_item_id else { continue }
            let stored = OutfitPieceRecord(
                id: piece.id,
                clothingID: clothingID,
                itemNameSnapshot: piece.item_name_snapshot,
                roleRaw: piece.clothing_role,
                displayOrder: index,
                isLocked: piece.is_locked
            )
            stored.outfit = record
            stored.clothing = byID[clothingID]
            context.insert(stored)
        }
        try? context.save()
        return true
    }

    private static func jpegData(for item: ClothingItem, images: ImageStore) -> Data? {
        if let url = images.fileURL(relativePath: item.imagePath), let data = try? Data(contentsOf: url) {
            return data
        }
        if let url = BundleImages.url(for: item.imageFilename), let data = try? Data(contentsOf: url) {
            return data
        }
        return nil
    }

    private static func objectPath(userID: UUID, clothingID: UUID) -> String {
        "\(userID.uuidString.lowercased())/\(clothingID.uuidString.lowercased()).jpg"
    }

    private static func userID(_ client: SupabaseClient) async -> UUID? {
        try? await client.auth.session.user.id
    }

    private static func blank(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func timestamp(_ value: String?) -> Date? {
        guard let value else { return nil }
        if let date = fractionalTimestamp.date(from: value) { return date }
        return plainTimestamp.date(from: value)
    }

    private static let fractionalTimestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainTimestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

private struct DailyContextWrite: Encodable {
    var id: UUID
    var displayName: String
    var timezone: String
    var lastActiveAt: String
    var context: DailyStylingContext

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case timezone
        case lastActiveAt = "last_active_at"
        case context = "styling_context"
    }
}

private struct DailyStylingContext: Encodable {
    var weather: DailyWeatherWrite
    var preferences: DailyPreferenceContext
    var history: PersonalizationPayload
    var observedAt: String
}

private struct DailyPreferenceContext: Encodable {
    var aesthetics: [String]
    var preferredColors: [String]
    var preferredOccasions: [String]
}

private struct DailyWeatherWrite: Encodable {
    var source: String
    var band: String
    var season: String
    var temperatureC: Int?
    var feelsLikeC: Int?
    var precipitationChance: Int?
    var condition: String?
    var fresh: Bool

    init(_ weather: WeatherContext) {
        source = weather.reflectsLiveForecast ? "forecast" : "seasonal"
        band = weather.band.rawValue
        season = weather.season.rawValue
        temperatureC = weather.temperatureC.map { Int($0.rounded()) }
        feelsLikeC = weather.feelsLikeC.map { Int($0.rounded()) }
        precipitationChance = weather.precipitationChance.map { Int(($0 * 100).rounded()) }
        condition = weather.condition
        fresh = weather.reflectsLiveForecast
    }
}

private struct ClothingRow: Codable {
    var id: UUID
    var user_id: UUID
    var name: String
    var category: String
    var subcategory: String?
    var brand: String?
    var primary_color: String?
    var secondary_colors: [String]
    var pattern: String?
    var material: String?
    var fit: String?
    var style_tags: [String]
    var formality: String?
    var seasons: [String]
    var warmth: String?
    var texture: String?
    var silhouette: String?
    var layering_role: String?
    var compatible_colors: [String]?
    var description: String?
    var original_image_path: String?
    var display_image_path: String?
    var purchase_price: Double?
    var purchase_date: String?
    var status: String
    var created_at: String
    var updated_at: String
}

private struct ClothingWrite: Encodable {
    var id: UUID
    var user_id: UUID
    var name: String
    var category: String
    var subcategory: String?
    var brand: String?
    var primary_color: String?
    var secondary_colors: [String]
    var pattern: String?
    var material: String?
    var fit: String?
    var style_tags: [String]
    var formality: String?
    var seasons: [String]
    var warmth: String?
    var texture: String?
    var silhouette: String?
    var layeringRole: String?
    var compatibleColors: [String]
    var description: String?
    var original_image_path: String?
    var display_image_path: String?
    var purchase_price: Double?
    var purchase_date: String?
    var status: String
    var created_at: String
    var updated_at: String

    init(item: ClothingItem, userID: UUID, imagePath: String?) {
        id = item.id
        user_id = userID
        let trimmed = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        name = trimmed.isEmpty ? "Untitled" : trimmed
        category = item.category.rawValue
        subcategory = item.subcategory.rawValue
        brand = item.brand
        primary_color = item.primaryColor
        secondary_colors = item.secondaryColors
        pattern = item.pattern
        material = item.material
        fit = item.fit
        style_tags = item.styleTags
        formality = item.formality?.rawValue
        seasons = item.seasons.map(\.rawValue)
        warmth = item.warmth?.rawValue
        texture = item.texture
        silhouette = item.silhouette
        layeringRole = item.layeringRole
        compatibleColors = item.compatibleColors
        description = item.visualDescription
        original_image_path = imagePath
        display_image_path = imagePath
        purchase_price = item.purchasePrice
        purchase_date = item.purchaseDate.map { ClosetSyncTimestamp.day(from: $0) }
        status = item.status.rawValue
        created_at = ClosetSyncTimestamp.string(from: item.createdAt)
        updated_at = ClosetSyncTimestamp.string(from: item.updatedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id, user_id, name, category, subcategory, brand, primary_color, secondary_colors
        case pattern, material, fit, style_tags, formality, seasons, warmth, texture, silhouette
        case layeringRole = "layering_role"
        case compatibleColors = "compatible_colors"
        case description
        case original_image_path, display_image_path, purchase_price, purchase_date, status
        case created_at, updated_at
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(user_id, forKey: .user_id)
        try container.encode(name, forKey: .name)
        try container.encode(category, forKey: .category)
        try container.encodeIfPresent(subcategory, forKey: .subcategory)
        try container.encodeIfPresent(brand, forKey: .brand)
        try container.encodeIfPresent(primary_color, forKey: .primary_color)
        try container.encode(secondary_colors, forKey: .secondary_colors)
        try container.encodeIfPresent(pattern, forKey: .pattern)
        try container.encodeIfPresent(material, forKey: .material)
        try container.encodeIfPresent(fit, forKey: .fit)
        try container.encode(style_tags, forKey: .style_tags)
        try container.encodeIfPresent(formality, forKey: .formality)
        try container.encode(seasons, forKey: .seasons)
        try container.encodeIfPresent(warmth, forKey: .warmth)
        try container.encodeIfPresent(texture, forKey: .texture)
        try container.encodeIfPresent(silhouette, forKey: .silhouette)
        try container.encodeIfPresent(layeringRole, forKey: .layeringRole)
        try container.encode(compatibleColors, forKey: .compatibleColors)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(original_image_path, forKey: .original_image_path)
        try container.encodeIfPresent(display_image_path, forKey: .display_image_path)
        try container.encodeIfPresent(purchase_price, forKey: .purchase_price)
        try container.encodeIfPresent(purchase_date, forKey: .purchase_date)
        try container.encode(status, forKey: .status)
        try container.encode(created_at, forKey: .created_at)
        try container.encode(updated_at, forKey: .updated_at)
    }
}

private struct OutfitRow: Codable {
    var id: UUID
    var user_id: UUID
    var name: String
    var occasion: String
    var style: String
    var explanation: String
    var layering: String?
    var adjustments: String?
    var is_favorite: Bool
    var created_at: String
    var updated_at: String

    init(outfit: Outfit, userID: UUID) {
        id = outfit.id
        user_id = userID
        name = outfit.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Outfit" : outfit.name
        occasion = outfit.occasion.rawValue
        style = outfit.style
        explanation = outfit.explanation
        layering = outfit.layering
        adjustments = outfit.adjustments
        is_favorite = outfit.isFavorite
        created_at = ClosetSyncTimestamp.string(from: outfit.createdAt)
        updated_at = ClosetSyncTimestamp.string(from: outfit.updatedAt)
    }
}

private struct OutfitItemRow: Codable {
    var id: UUID
    var outfit_id: UUID
    var clothing_item_id: UUID?
    var item_name_snapshot: String
    var clothing_role: String
    var display_order: Int
    var is_locked: Bool

    init(piece: OutfitPieceRef, outfitID: UUID, order: Int) {
        id = piece.id
        outfit_id = outfitID
        clothing_item_id = piece.itemID
        item_name_snapshot = piece.itemName.isEmpty ? "Piece" : piece.itemName
        clothing_role = piece.role.rawValue
        display_order = order
        is_locked = piece.isLocked
    }
}

private enum ClosetSyncTimestamp {
    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func day(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
