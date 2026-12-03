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
    /// An existing account that signed up before first and last name were collected.
    @Published var needsName = false
    /// The feature tour before sign-in is shown once per install.
    @Published var hasSeenIntro: Bool {
        didSet { defaults.set(hasSeenIntro, forKey: Keys.intro) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = SessionMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .signedOut
        appearance = AppearanceSetting(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        openAddOnLaunch = defaults.bool(forKey: Keys.openAdd)
        needsOnboarding = defaults.bool(forKey: Keys.onboarding)
        hasSeenIntro = defaults.bool(forKey: Keys.intro) || defaults.string(forKey: Keys.mode).map { $0 != SessionMode.signedOut.rawValue } == true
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
        static let intro = "rotation.intro.seen"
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
    private let defaults: UserDefaults

    init(context: ModelContext, session: SessionStore, defaults: UserDefaults = .standard) {
        self.context = context
        self.session = session
        self.defaults = defaults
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
            weather: weather,
            defaults: defaults
        )
        self.personalStylist = PersonalStylistStore(
            repository: dailyRepository,
            session: session,
            closet: closet,
            outfits: outfits,
            profile: profile,
            weather: weather,
            defaults: defaults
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
            guard let stored = client.auth.currentSession, !stored.isExpired else {
                accountEmail = nil
                session.signOut()
                return
            }
            current = stored
        }
        accountEmail = current.user.email ?? "Signed in"
        let replaced: Bool
        do {
            replaced = try adoptAccount(userID: current.user.id, isNewAccount: false, claimUnownedCloset: true)
        } catch {
            accountEmail = nil
            session.signOut()
            return
        }
        if session.mode != .local {
            try? enterPersonalWardrobe(seedCatalog: !replaced)
        }
        noteAccount(current.user)
        if await ClosetSync.reconcile(context: context, images: images) {
            reload()
        }
    }

    /// Keeps the on-device closet when this user already owns it. A different account, including a new signup, gets an empty closet instead of the previous person's clothes and name.
    @discardableResult
    func adoptAccount(userID: UUID, isNewAccount: Bool, claimUnownedCloset: Bool = false) throws -> Bool {
        let replacing = AccountWardrobe.replacesExisting(
            storedOwnerID: defaults.string(forKey: AccountWardrobe.ownerKey),
            incomingOwnerID: userID,
            isNewAccount: isNewAccount,
            hasPersonalWardrobe: personalWardrobeExists(),
            claimUnownedCloset: claimUnownedCloset
        )
        if replacing {
            try clearPersonalWardrobe()
        }
        defaults.set(userID.uuidString.lowercased(), forKey: AccountWardrobe.ownerKey)
        return replacing
    }

    func refreshAccountCloset() async {
        if await ClosetSync.reconcile(context: context, images: images) {
            reload()
        }
    }

    /// Copies a stored first and last name onto the local profile when this account does not already have one. Accounts without both stay on the name step.
    func noteAccount(_ user: User) {
        let first = AccountCredentials.metadataValue(user.userMetadata, key: "first_name")
        let last = AccountCredentials.metadataValue(user.userMetadata, key: "last_name")
        if AccountCredentials.hasSeparateName(first: first, last: last) {
            let full = AccountCredentials.displayName(first: first ?? "", last: last ?? "")
            if profile.profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !full.isEmpty {
                var copy = profile.profile
                copy.displayName = full
                try? profile.save(copy)
            }
            session.needsName = false
            session.needsOnboarding = false
        } else {
            session.needsName = true
            session.needsOnboarding = false
        }
    }

    /// Writes the name onto the existing auth user and the local profile. Clothing rows stay on this user id.
    func saveAccountName(first: String, last: String) async throws {
        let trimmedFirst = first.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLast = last.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = AccountCredentials.displayName(first: trimmedFirst, last: trimmedLast)
        guard AccountCredentials.hasSeparateName(first: trimmedFirst, last: trimmedLast),
              let client = RotationSupabase.client else {
            throw AccountNameError.incomplete
        }
        let user = try await client.auth.update(user: UserAttributes(data: [
            "first_name": .string(trimmedFirst),
            "last_name": .string(trimmedLast),
            "full_name": .string(full),
        ]))
        var copy = profile.profile
        copy.displayName = full
        try profile.save(copy)
        let row = ProfileNameWrite(id: user.id, displayName: full)
        _ = try? await client.from("profiles").upsert(row, returning: .minimal).execute()
        session.needsName = false
        session.needsOnboarding = false
    }

    func signOut() async {
        if let client = RotationSupabase.client {
            try? await client.auth.signOut()
        }
        accountEmail = nil
        session.signOut()
    }

    func enterPersonalWardrobe(seedCatalog: Bool = true) throws {
        if seedCatalog {
            try PersonalWardrobeSeeder(context: context).seedIfNeeded()
        }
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
        defaults.removeObject(forKey: AccountWardrobe.ownerKey)
        session.signOut()
        reload()
    }

    private func personalWardrobeExists() -> Bool {
        let clothes = (try? context.fetch(FetchDescriptor<ClothingRecord>())) ?? []
        if clothes.contains(where: { $0.ownerKey == OwnerKey.local && !$0.isDemo }) { return true }
        let outfits = (try? context.fetch(FetchDescriptor<OutfitRecord>())) ?? []
        if outfits.contains(where: { $0.ownerKey == OwnerKey.local && !$0.isDemo }) { return true }
        let profiles = (try? context.fetch(FetchDescriptor<ProfileRecord>())) ?? []
        if profiles.contains(where: { !$0.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { return true }
        let purchases = (try? context.fetch(FetchDescriptor<PurchaseRecord>())) ?? []
        if purchases.contains(where: { $0.ownerKey == OwnerKey.local }) { return true }
        let edits = (try? context.fetch(FetchDescriptor<DailyRecommendationRecord>())) ?? []
        return edits.contains { $0.ownerKey == OwnerKey.local }
    }

    /// Drops this phone's copy of a closet. The signed-in user's rows in Supabase are left alone.
    private func clearPersonalWardrobe() throws {
        let outfits = try context.fetch(FetchDescriptor<OutfitRecord>())
        for record in outfits where record.ownerKey == OwnerKey.local && !record.isDemo {
            context.delete(record)
        }
        let clothes = try context.fetch(FetchDescriptor<ClothingRecord>())
        for record in clothes where record.ownerKey == OwnerKey.local && !record.isDemo {
            images.remove(relativePath: record.imagePath)
            context.delete(record)
        }
        for record in try context.fetch(FetchDescriptor<WearRecord>()) where record.ownerKey == OwnerKey.local {
            context.delete(record)
        }
        for record in try context.fetch(FetchDescriptor<PurchaseRecord>()) where record.ownerKey == OwnerKey.local {
            images.remove(relativePath: record.imagePath)
            context.delete(record)
        }
        for record in try context.fetch(FetchDescriptor<FeedbackRecord>()) where record.ownerKey == OwnerKey.local {
            context.delete(record)
        }
        for record in try context.fetch(FetchDescriptor<DailyRecommendationRecord>()) where record.ownerKey == OwnerKey.local {
            context.delete(record)
        }
        try context.save()
        try profile.save(.empty())
        defaults.set(true, forKey: AccountWardrobe.catalogClosedKey)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("rotation.daily.aiAttempts.") {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: "rotation.daily.occasion")
        if defaults === UserDefaults.standard {
            GarmentDisplayPreferences.shared.removeAll()
        } else {
            defaults.removeObject(forKey: "rotation.garmentDisplay.v1")
        }
        daily.resetForSessionChange()
        personalStylist.removeAll()
        reload()
    }
}

enum AccountWardrobe {
    static let ownerKey = "rotation.account.userID"
    static let catalogClosedKey = "rotation.wardrobe.catalogClosed"

    static func replacesExisting(
        storedOwnerID: String?,
        incomingOwnerID: UUID,
        isNewAccount: Bool,
        hasPersonalWardrobe: Bool,
        claimUnownedCloset: Bool = false
    ) -> Bool {
        let incoming = incomingOwnerID.uuidString.lowercased()
        if storedOwnerID?.lowercased() == incoming {
            return false
        }
        if storedOwnerID != nil {
            return true
        }
        return hasPersonalWardrobe && (isNewAccount || !claimUnownedCloset)
    }
}

private struct ProfileNameWrite: Encodable {
    var id: UUID
    var displayName: String

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
    }
}

enum AccountNameError: Error {
    case incomplete
}

enum AppTab: Hashable {
    case today, closet, studio, social, profile
}

@MainActor
final class TabRouter: ObservableObject {
    @Published var tab: AppTab = .today
    /// The add-to-wardrobe sheet, presented over the closet.
    @Published var showsAdd = false
    @Published var closetSection: ClosetSection = .pieces
    /// The AI styling flow, pushed from the AI Stylist landing.
    @Published var showsAIStylist = false

    func openAdd() {
        tab = .closet
        closetSection = .pieces
        showsAdd = true
    }

    func openSavedOutfits() {
        closetSection = .saved
        tab = .closet
    }
}

enum ClosetSection: Hashable {
    case pieces, saved
}
