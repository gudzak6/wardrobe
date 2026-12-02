import Auth
import Combine
import Foundation
import Supabase
import SwiftData
import SwiftUI
import UIKit

@MainActor
final class SessionStore: ObservableObject {
    @Published var mode: SessionMode {
        didSet { defaults.set(mode.rawValue, forKey: Keys.mode) }
    }
    @Published var appearance: AppearanceSetting {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    @Published var openAddOnLaunch: Bool {
        didSet { defaults.set(openAddOnLaunch, forKey: Keys.openAdd) }
    }
    /// Set when an account is created. Cleared after the name and first-closet steps.
    @Published var needsOnboarding: Bool {
        didSet { defaults.set(needsOnboarding, forKey: Keys.onboarding) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = SessionMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .signedOut
        appearance = AppearanceSetting(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        openAddOnLaunch = defaults.bool(forKey: Keys.openAdd)
        needsOnboarding = defaults.bool(forKey: Keys.onboarding)
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var visibleOwnerKeys: Set<String> {
        switch mode {
        case .signedOut: []
        case .local: [OwnerKey.local]
        case .demo: [OwnerKey.demo]
        }
    }

    func enterDemo() {
        mode = .demo
    }

    func enterLocalAdding() {
        openAddOnLaunch = true
        mode = .local
    }

    func signOut() {
        mode = .signedOut
    }

    private enum Keys {
        static let mode = "rotation.sessionMode"
        static let appearance = "rotation.appearance"
        static let openAdd = "rotation.openAddOnLaunch"
        static let onboarding = "rotation.onboarding.pending"
    }
}

@MainActor
final class ClosetStore: ObservableObject {
    @Published private(set) var items: [ClothingItem] = []
    private let repository: any ClothingRepository

    init(repository: any ClothingRepository) {
        self.repository = repository
    }

    func reload() {
        items = (try? repository.fetchAll()) ?? items
    }

    func visible(to session: SessionStore, includeArchived: Bool = false) -> [ClothingItem] {
        items.filter { item in
            session.visibleOwnerKeys.contains(item.ownerKey) && (includeArchived || item.status == .active)
        }
    }

    func item(id: UUID) -> ClothingItem? {
        items.first { $0.id == id }
    }

    func upsert(_ item: ClothingItem) throws {
        try repository.upsert(item)
        reload()
    }

    func delete(id: UUID) throws {
        try repository.delete(id: id)
        reload()
    }
}

@MainActor
final class OutfitStore: ObservableObject {
    @Published private(set) var outfits: [Outfit] = []
    @Published private(set) var wearEvents: [WearEvent] = []
    private let repository: any OutfitRepository

    init(repository: any OutfitRepository) {
        self.repository = repository
    }

    func reload() {
        outfits = (try? repository.fetchAll()) ?? outfits
        wearEvents = (try? repository.fetchWearEvents()) ?? wearEvents
    }

    func visible(to session: SessionStore, closet: [ClothingItem]) -> [Outfit] {
        let knownIDs = Set(closet.map(\.id))
        let visibleIDs = Set(closet.filter { session.visibleOwnerKeys.contains($0.ownerKey) }.map(\.id))
        return outfits.filter { outfit in
            !outfit.pieces.isEmpty && outfit.pieces.allSatisfy { piece in
                visibleIDs.contains(piece.itemID) || !knownIDs.contains(piece.itemID)
            }
        }.sorted { $0.createdAt > $1.createdAt }
    }

    func savedMatching(_ draft: OutfitDraft, session: SessionStore, closet: [ClothingItem]) -> Outfit? {
        visible(to: session, closet: closet).first { $0.signature == draft.signature }
    }

    func containing(itemID: UUID, session: SessionStore, closet: [ClothingItem]) -> [Outfit] {
        visible(to: session, closet: closet).filter { $0.pieces.contains { $0.itemID == itemID } }
    }

    func wornToday(_ draft: OutfitDraft) -> Bool {
        let matches = Set(outfits.filter { $0.signature == draft.signature }.map(\.id))
        return wearEvents.contains { matches.contains($0.outfitID) && Calendar.current.isDateInToday($0.wornOn) }
    }

    func wearCount(for outfitID: UUID) -> Int {
        wearEvents.filter { $0.outfitID == outfitID }.count
    }

    @discardableResult
    func save(draft: OutfitDraft, ownerKey: String = OwnerKey.local) throws -> Outfit {
        let outfit = try repository.save(draft: draft, ownerKey: ownerKey)
        reload()
        return outfit
    }

    func toggleFavorite(id: UUID) throws {
        guard let outfit = outfits.first(where: { $0.id == id }) else { return }
        try repository.setFavorite(id: id, isFavorite: !outfit.isFavorite)
        reload()
    }

    func delete(id: UUID) throws {
        try repository.delete(id: id)
        reload()
    }

    func duplicate(id: UUID) throws {
        _ = try repository.duplicate(id: id)
        reload()
    }

    func markWorn(draft: OutfitDraft, ownerKey: String = OwnerKey.local, on date: Date = .now) throws {
        try repository.markWorn(draft: draft, ownerKey: ownerKey, on: date)
        reload()
    }
}

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profile = UserProfile.empty()
    private let repository: any ProfileRepository

    init(repository: any ProfileRepository) {
        self.repository = repository
    }

    func reload() {
        if let loaded = try? repository.fetch() {
            profile = loaded
        }
    }

    func save(_ profile: UserProfile) throws {
        var copy = profile
        copy.updatedAt = .now
        try repository.save(copy)
        reload()
    }
}

@MainActor
final class PurchaseStore: ObservableObject {
    @Published private(set) var purchases: [Purchase] = []
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func reload() {
        let records = (try? context.fetch(FetchDescriptor<PurchaseRecord>())) ?? []
        purchases = records.map { record in
            Purchase(
                id: record.id,
                ownerKey: record.ownerKey,
                clothingID: record.clothingID,
                productName: record.productName,
                brand: record.brand,
                retailer: record.retailer,
                productURL: record.productURL,
                price: record.price,
                purchasedOn: record.purchasedOn,
                status: PurchaseStatus(rawValue: record.statusRaw) ?? .ordered,
                imagePath: record.imagePath,
                createdAt: record.createdAt,
                updatedAt: record.updatedAt
            )
        }
    }
}

@MainActor
final class AppEnvironment: ObservableObject {
    let session: SessionStore
    let closet: ClosetStore
    let outfits: OutfitStore
    let profile: ProfileStore
    let purchases: PurchaseStore
    let images: ImageStore
    let weather: WeatherService
    let daily: DailyEditStore
    let personalStylist: PersonalStylistStore
    let stylist = DeterministicStylist()
    /// The signed-in Supabase email. AI styling and photo analysis need this session.
    @Published private(set) var accountEmail: String?
    private let seeder: DemoWardrobeSeeder
    private let context: ModelContext

    init(context: ModelContext, session: SessionStore) {
        self.context = context
        self.session = session
        self.images = ImageStore()
        self.seeder = DemoWardrobeSeeder(context: context)
        self.closet = ClosetStore(repository: SwiftDataClothingRepository(context: context))
        self.outfits = OutfitStore(repository: SwiftDataOutfitRepository(context: context))
        self.profile = ProfileStore(repository: SwiftDataProfileRepository(context: context))
        self.purchases = PurchaseStore(context: context)
        self.weather = WeatherService()
        let dailyRepository = SwiftDataDailyEditRepository(context: context)
        self.daily = DailyEditStore(
            repository: dailyRepository,
            session: session,
            closet: closet,
            outfits: outfits,
            profile: profile,
            weather: weather
        )
        self.personalStylist = PersonalStylistStore(
            repository: dailyRepository,
            session: session,
            closet: closet,
            outfits: outfits,
            profile: profile,
            weather: weather
        )
    }

    func bootstrap() throws {
        try PersonalWardrobeSeeder(context: context).seedIfNeeded()
        if session.mode == .demo {
            try seeder.seedIfNeeded()
        }
        reload()
    }

    /// Opens the wardrobe only when a Supabase session exists. A missing session returns to the sign-in page.
    func restoreRemoteSession() async {
        guard let client = RotationSupabase.client else {
            accountEmail = nil
            session.signOut()
            return
        }
        let current: Session
        do {
            current = try await client.auth.session
        } catch AuthError.sessionMissing {
            accountEmail = nil
            session.signOut()
            return
        } catch {
            guard let stored = client.auth.currentSession else {
                accountEmail = nil
                session.signOut()
                return
            }
            current = stored
        }
        accountEmail = current.user.email ?? "Signed in"
        if session.mode != .local {
            try? enterPersonalWardrobe()
        }
        if await ClosetSync.reconcile(context: context, images: images) {
            reload()
        }
    }

    func signOut() async {
        if let client = RotationSupabase.client {
            try? await client.auth.signOut()
        }
        accountEmail = nil
        session.signOut()
    }

    func enterPersonalWardrobe() throws {
        try PersonalWardrobeSeeder(context: context).seedIfNeeded()
        session.openAddOnLaunch = false
        session.mode = .local
        reload()
    }

    func enterDemo() throws {
        try seeder.seedIfNeeded()
        session.enterDemo()
        reload()
    }

    func reload() {
        closet.reload()
        outfits.reload()
        profile.reload()
        purchases.reload()
    }

    func saveClothing(_ item: ClothingItem, image: UIImage?) throws {
        var copy = item
        if let image {
            copy.imagePath = try images.saveJPEG(image)
        }
        let trimmed = copy.name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.name = trimmed
        copy.updatedAt = .now
        try closet.upsert(copy)
        daily.reconcileWardrobe()
        personalStylist.reconcileWardrobe()
        let saved = copy
        Task { await ClosetSync.push(item: saved, images: images) }
    }

    func replaceImage(id: UUID, image: UIImage) throws {
        guard var item = closet.item(id: id) else { return }
        item.imagePath = try images.saveJPEG(image)
        item.updatedAt = .now
        try closet.upsert(item)
        let saved = item
        Task { await ClosetSync.push(item: saved, images: images) }
    }

    /// Swaps in a retailer photo. The clothing ID, original photograph, metadata, outfits, and wear history stay.
    @discardableResult
    func replaceProductImage(id: UUID, image: UIImage, productURL: String) throws -> Bool {
        guard var item = closet.item(id: id) else { return false }
        let path = try images.saveJPEG(image)
        item = ProductImageReplacement.applying(imagePath: path, productURL: productURL, to: item)
        item.updatedAt = .now
        try closet.upsert(item)
        let saved = item
        Task { await ClosetSync.push(item: saved, images: images) }
        return true
    }

    func archive(id: UUID) throws {
        guard var item = closet.item(id: id) else { return }
        item.status = .archived
        item.updatedAt = .now
        try closet.upsert(item)
        daily.reconcileWardrobe()
        personalStylist.reconcileWardrobe()
        let saved = item
        Task { await ClosetSync.push(item: saved, images: images) }
    }

    func deleteClothing(id: UUID) throws {
        let remote = closet.item(id: id).map { !$0.isDemo && $0.ownerKey == OwnerKey.local } ?? false
        try closet.delete(id: id)
        daily.reconcileWardrobe()
        personalStylist.reconcileWardrobe()
        if remote {
            Task { await ClosetSync.removeClothing(id: id) }
        }
    }

    func saveOutfit(_ draft: OutfitDraft) throws {
        let saved = try outfits.save(draft: draft)
        guard session.mode == .local, saved.ownerKey == OwnerKey.local, !saved.isDemo else { return }
        Task { await ClosetSync.push(outfit: saved, context: context, images: images) }
    }

    func markWorn(_ draft: OutfitDraft) throws {
        try outfits.markWorn(draft: draft)
        closet.reload()
    }

    func resetDemo() throws {
        try seeder.resetDemo()
        session.enterDemo()
        reload()
        daily.resetForSessionChange()
        personalStylist.resetForSessionChange()
    }

    func deleteAccount() async throws {
        for item in try context.fetch(FetchDescriptor<ClothingRecord>()) { context.delete(item) }
        for outfit in try context.fetch(FetchDescriptor<OutfitRecord>()) { context.delete(outfit) }
        for purchase in try context.fetch(FetchDescriptor<PurchaseRecord>()) { context.delete(purchase) }
        for profile in try context.fetch(FetchDescriptor<ProfileRecord>()) { context.delete(profile) }
        for feedback in try context.fetch(FetchDescriptor<FeedbackRecord>()) { context.delete(feedback) }
        for edit in try context.fetch(FetchDescriptor<DailyRecommendationRecord>()) { context.delete(edit) }
        try context.save()
        daily.resetForSessionChange()
        personalStylist.removeAll()
        images.removeAll()
        GarmentDisplayPreferences.shared.removeAll()
        UserDefaults.standard.set(false, forKey: "rotation.demoSeeded.v1")
        session.needsOnboarding = false
        if let client = RotationSupabase.client {
            try? await client.auth.signOut()
        }
        session.signOut()
        reload()
    }
}

enum AppTab: Hashable {
    case today, closet, add, studio, profile
}

@MainActor
final class TabRouter: ObservableObject {
    @Published var tab: AppTab = .today
}
