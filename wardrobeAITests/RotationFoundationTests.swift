import SwiftData
import XCTest
@testable import wardrobeAI

@MainActor
final class RotationFoundationTests: XCTestCase {
    func testAccountSignupAcceptsEmailPasswordAndName() {
        XCTAssertTrue(AccountCredentials.emailIsValid("ada@rotation.app"))
        XCTAssertFalse(AccountCredentials.emailIsValid("ada"))
        XCTAssertFalse(AccountCredentials.emailIsValid("ada @rotation.app"))
        let password = AccountCredentials.passwordRules("closet1a")
        XCTAssertTrue(password.isValid)
        XCTAssertFalse(AccountCredentials.passwordRules("closet").isValid)
        XCTAssertFalse(AccountCredentials.passwordRules("closet 1").isValid)
        XCTAssertFalse(AccountCredentials.passwordRules("12345678").isValid)
        XCTAssertEqual(AccountCredentials.displayName(first: " Ada ", last: "Lovelace"), "Ada Lovelace")
        XCTAssertEqual(AccountCredentials.displayName(first: "Ada", last: " "), "Ada")
        XCTAssertFalse(AccountCredentials.hasSeparateName(first: nil, last: nil))
        XCTAssertFalse(AccountCredentials.hasSeparateName(first: "Ada", last: " "))
        XCTAssertTrue(AccountCredentials.hasSeparateName(first: " Ada ", last: "Lovelace"))
        let first = UUID()
        let second = UUID()
        XCTAssertTrue(AccountWardrobe.replacesExisting(storedOwnerID: nil, incomingOwnerID: first, isNewAccount: true, hasPersonalWardrobe: true))
        XCTAssertFalse(AccountWardrobe.replacesExisting(storedOwnerID: nil, incomingOwnerID: first, isNewAccount: false, hasPersonalWardrobe: true, claimUnownedCloset: true))
        XCTAssertFalse(AccountWardrobe.replacesExisting(storedOwnerID: first.uuidString, incomingOwnerID: first, isNewAccount: false, hasPersonalWardrobe: true))
        XCTAssertTrue(AccountWardrobe.replacesExisting(storedOwnerID: first.uuidString, incomingOwnerID: second, isNewAccount: false, hasPersonalWardrobe: true))
    }

    func testNewAccountStartsWithoutThePreviousCloset() throws {
        let suite = "rotation.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Persistence.schema, configurations: [configuration])
        let session = SessionStore(defaults: defaults)
        let app = AppEnvironment(context: container.mainContext, session: session, defaults: defaults)

        var coat = ClothingItem.draft(source: .library)
        coat.name = "Navy coat"
        try app.closet.upsert(coat)
        var demo = ClothingItem.draft(source: .library, ownerKey: OwnerKey.demo)
        demo.name = "Demo tee"
        demo.isDemo = true
        try app.closet.upsert(demo)
        var profile = app.profile.profile
        profile.displayName = "Previous Owner"
        try app.profile.save(profile)

        let first = UUID()
        XCTAssertTrue(try app.adoptAccount(userID: first, isNewAccount: true))
        XCTAssertFalse(app.closet.items.contains { $0.name == "Navy coat" })
        XCTAssertTrue(app.closet.items.contains { $0.name == "Demo tee" })
        XCTAssertEqual(app.profile.profile.displayName, "")

        var shirt = ClothingItem.draft(source: .library)
        shirt.name = "New shirt"
        try app.closet.upsert(shirt)
        XCTAssertFalse(try app.adoptAccount(userID: first, isNewAccount: false))
        XCTAssertTrue(app.closet.items.contains { $0.name == "New shirt" })

        XCTAssertTrue(try app.adoptAccount(userID: UUID(), isNewAccount: false))
        XCTAssertFalse(app.closet.items.contains { $0.name == "New shirt" })
        XCTAssertTrue(app.closet.items.contains { $0.name == "Demo tee" })
    }

    func testCatalogIsConsistent() throws {
        let catalog = try DemoCatalog.load()
        XCTAssertEqual(catalog.items.count, 98)
        XCTAssertEqual(catalog.outfits.count, 6)
        let ids = Set(catalog.items.map(\.id))
        XCTAssertEqual(ids.count, 98)
        XCTAssertFalse(catalog.items.contains { $0.category == .shoes })
        for outfit in catalog.outfits {
            XCTAssertTrue(outfit.pieces.contains { $0.role == .top })
            XCTAssertTrue(outfit.pieces.contains { $0.role == .bottom })
            XCTAssertFalse(outfit.pieces.contains { $0.role == .footwear })
            for piece in outfit.pieces {
                XCTAssertTrue(ids.contains(piece.itemID), outfit.name)
            }
        }
        let brands = Set(catalog.items.compactMap(\.brand))
        XCTAssertTrue(brands.isSuperset(of: ["H&M", "Uniqlo", "Columbia", "Calvin Klein"]))
    }

    func testStylistUsesOnlyRealClothes() throws {
        let items = try demoItems()
        let stylist = DeterministicStylist()
        let drafts = stylist.dailyOutfits(items: items, rotation: 2)
        XCTAssertGreaterThan(drafts.count, 1)
        let signatures = Set(drafts.map(\.signature))
        XCTAssertEqual(signatures.count, drafts.count)
        let ids = Set(items.map(\.id))
        for draft in drafts {
            XCTAssertTrue(draft.pieces.allSatisfy { ids.contains($0.itemID) })
            XCTAssertTrue(draft.missingCategories.contains(.shoes))
            XCTAssertFalse(draft.explanation.isEmpty)
        }
        let readiness = stylist.readiness(for: items)
        XCTAssertTrue(readiness.canDress)
        XCTAssertTrue(readiness.missingShoes)
        XCTAssertTrue(stylist.dailyOutfits(items: []).isEmpty)
    }

    func testLockedItemSurvivesRegenerate() throws {
        let items = try demoItems()
        let stylist = DeterministicStylist()
        let anchor = try XCTUnwrap(items.first { $0.name == "Green rugby polo" })
        var request = StylingRequest()
        request.lockedIDs = [anchor.id]
        request.requiredIDs = [anchor.id]
        let original = try XCTUnwrap(stylist.outfits(items: items, request: request, anchors: [anchor], step: 0).first)
        let regenerated = stylist.regenerate(original, items: items, request: request, step: 4)
        XCTAssertTrue(regenerated.pieces.contains { $0.itemID == anchor.id })
        XCTAssertTrue(Set(regenerated.pieces.map(\.itemID)).isSubset(of: Set(items.map(\.id))))
    }

    func testExcludedItemIsLeftOut() throws {
        let items = try demoItems()
        let white = try XCTUnwrap(items.first { $0.name == "White T-shirt" })
        var request = StylingRequest()
        request.excludedIDs = [white.id]
        let drafts = DeterministicStylist().dailyOutfits(items: items, request: request, rotation: 0)
        XCTAssertFalse(drafts.contains { $0.pieces.contains { $0.itemID == white.id } })
    }

    func testClosetQuery() {
        let now = Date()
        let tee = sample(name: "White T-shirt", category: .tops, subcategory: .tShirt, color: "White", wear: 2, created: now)
        let jeans = sample(name: "Blue jeans", category: .bottoms, subcategory: .jeans, color: "Blue", wear: 5, created: now.addingTimeInterval(-100))
        var query = ClosetQuery()
        query.text = "jeans"
        XCTAssertEqual(query.apply(to: [tee, jeans]).map(\.name), ["Blue jeans"])
        query = ClosetQuery(sort: .mostWorn)
        XCTAssertEqual(query.apply(to: [tee, jeans]).map(\.name), ["Blue jeans", "White T-shirt"])
        query = ClosetQuery(category: .shoes)
        XCTAssertTrue(query.apply(to: [tee, jeans]).isEmpty)
    }

    func testSeedIsIdempotent() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Persistence.schema, configurations: [configuration])
        let context = container.mainContext
        let seeder = DemoWardrobeSeeder(context: context)
        try seeder.seedIfNeeded()
        let repository = SwiftDataClothingRepository(context: context)
        let first = try repository.fetchAll()
        XCTAssertEqual(first.count, 98)
        XCTAssertTrue(first.allSatisfy { $0.isDemo && $0.ownerKey == OwnerKey.demo })
        try seeder.seedIfNeeded()
        XCTAssertEqual(try repository.fetchAll().count, 98)
    }

    func testDailyEditKeepsASavedLookWhenAIArrives() {
        let saved = sampleLook(.reliable, name: "Saved navy", saved: true)
        let worn = sampleLook(.discovery, name: "Worn olive", worn: true)
        let incoming = [
            sampleLook(.reliable, name: "AI navy"),
            sampleLook(.discovery, name: "AI olive"),
            sampleLook(.elevated, name: "AI stone"),
        ]
        let adopted = DailyEditMerge.adopt(incoming, keeping: [saved, worn])
        XCTAssertEqual(adopted.map(\.name), ["Saved navy", "Worn olive", "AI stone"])
        XCTAssertEqual(adopted.map(\.intent), StylingIntent.allCases)
        XCTAssertFalse(WeatherContext.unknown().reflectsLiveForecast)
        var live = WeatherContext.manual(.mild)
        live.isManual = false
        live.temperatureC = 18
        XCTAssertTrue(live.reflectsLiveForecast)
    }

    func testLocalDailyEditHasThreeDistinctIntents() throws {
        let items = try demoItems()
        let stylist = DailyStylist()
        let looks = stylist.localLooks(
            items: items, occasion: .everyday, weather: .manual(.cool), profile: .empty(),
            history: PersonalizationPayload(), intents: StylingIntent.allCases, seed: 3
        )
        XCTAssertEqual(looks.map(\.intent), StylingIntent.allCases)
        XCTAssertEqual(Set(looks.map(\.signature)).count, 3)
        let ids = Set(items.map(\.id))
        for look in looks {
            XCTAssertTrue(look.itemIDs.allSatisfy(ids.contains))
            XCTAssertTrue(look.pieces.contains { $0.role == .top })
            XCTAssertTrue(look.pieces.contains { $0.role == .bottom })
            XCTAssertTrue(look.missingCategories.contains(.shoes))
            XCTAssertEqual(look.source, .local)
            XCTAssertFalse(look.explanation.isEmpty)
        }
    }

    func testValidationDropsInventedAndIncompleteLooks() throws {
        let items = try demoItems()
        let top = try XCTUnwrap(items.first { $0.role == .top })
        let bottom = try XCTUnwrap(items.first { $0.role == .bottom })
        let payloads = [
            GeminiGateway.DailyPayload(intent: "elevated", name: "Invented", pieces: [
                .init(itemId: UUID().uuidString, role: "top"),
                .init(itemId: bottom.id.uuidString, role: "bottom"),
            ]),
            GeminiGateway.DailyPayload(intent: "reliable", name: "Real", pieces: [
                .init(itemId: top.id.uuidString, role: "bottom"),
                .init(itemId: bottom.id.uuidString, role: "bottom"),
                .init(itemId: "shoe-1", role: "footwear"),
            ], explanation: "The tee works with the jeans.", missingCategories: []),
        ]
        let looks = DailyStylist().validate(payloads, intents: StylingIntent.allCases, items: items, occasion: .everyday, weather: .manual(.mild))
        XCTAssertEqual(looks.count, 1)
        let look = try XCTUnwrap(looks.first)
        XCTAssertEqual(look.intent, .reliable)
        XCTAssertEqual(look.source, .gemini)
        XCTAssertEqual(Set(look.itemIDs), [top.id, bottom.id])
        XCTAssertEqual(look.pieces.first { $0.itemID == top.id }?.role, .top)
        XCTAssertTrue(look.missingCategories.contains(.shoes))
    }

    func testRepairReplacesArchivedPiece() throws {
        var items = try demoItems()
        let stylist = DailyStylist()
        let looks = stylist.localLooks(
            items: items, occasion: .everyday, weather: .manual(.mild), profile: .empty(),
            history: PersonalizationPayload(), intents: StylingIntent.allCases, seed: 0
        )
        let edit = DailyRecommendations(
            userID: "local", ownerKey: OwnerKey.demo, day: DailyKey.day(), occasion: .everyday,
            weather: .manual(.mild), looks: looks, generatedAt: .now,
            wardrobeVersion: DailyKey.wardrobeVersion(items), model: nil
        )
        let archivedID = try XCTUnwrap(looks.first?.pieces.first { $0.role == .top }?.itemID)
        let index = try XCTUnwrap(items.firstIndex { $0.id == archivedID })
        items[index].status = .archived
        let repaired = try XCTUnwrap(stylist.repair(edit, items: items, profile: .empty(), history: PersonalizationPayload()))
        XCTAssertEqual(repaired.looks.count, 3)
        XCTAssertFalse(repaired.looks.contains { $0.itemIDs.contains(archivedID) })
        XCTAssertTrue(repaired.looks.allSatisfy { look in look.pieces.contains { $0.role == .top } })
        XCTAssertNil(stylist.repair(repaired, items: items, profile: .empty(), history: PersonalizationPayload()))
    }

    func testReplaceTopKeepsOtherPieces() throws {
        let items = try demoItems()
        let stylist = DailyStylist()
        let look = try XCTUnwrap(stylist.localLooks(
            items: items, occasion: .everyday, weather: .manual(.mild), profile: .empty(),
            history: PersonalizationPayload(), intents: [.reliable], seed: 1
        ).first)
        let refined = try XCTUnwrap(stylist.refineLocally(
            look, action: .replace(.top), items: items, occasion: .everyday, weather: .manual(.mild),
            profile: .empty(), history: PersonalizationPayload(), others: [], seed: 2
        ))
        XCTAssertNotEqual(refined.pieces.first { $0.role == .top }?.itemID, look.pieces.first { $0.role == .top }?.itemID)
        XCTAssertEqual(refined.pieces.first { $0.role == .bottom }?.itemID, look.pieces.first { $0.role == .bottom }?.itemID)
        XCTAssertEqual(refined.intent, look.intent)
    }

    func testWardrobeVersionIgnoresWearAndTracksArchive() throws {
        var items = try demoItems()
        let original = DailyKey.wardrobeVersion(items)
        items[0].wearCount += 3
        items[0].updatedAt = .now
        XCTAssertEqual(DailyKey.wardrobeVersion(items), original)
        items[0].status = .archived
        XCTAssertNotEqual(DailyKey.wardrobeVersion(items), original)
    }

    func testDailyEditPersistsPerDayAndOccasion() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Persistence.schema, configurations: [configuration])
        let repository = SwiftDataDailyEditRepository(context: container.mainContext)
        let items = try demoItems()
        let looks = DailyStylist().localLooks(
            items: items, occasion: .office, weather: .manual(.cold), profile: .empty(),
            history: PersonalizationPayload(), intents: StylingIntent.allCases, seed: 0
        )
        let edit = DailyRecommendations(
            userID: "user", ownerKey: OwnerKey.demo, day: "2026-11-29", occasion: .office,
            weather: .manual(.cold), looks: looks, generatedAt: .now, wardrobeVersion: "v1", model: nil
        )
        try repository.save(edit)
        try repository.save(edit)
        XCTAssertEqual(try repository.fetch(userID: "user", ownerKey: OwnerKey.demo, day: "2026-11-29", occasion: .office), edit)
        XCTAssertNil(try repository.fetch(userID: "user", ownerKey: OwnerKey.demo, day: "2026-11-29", occasion: .dinner))
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<DailyRecommendationRecord>()).count, 1)
        try repository.pruneBefore(day: "2026-11-30")
        XCTAssertNil(try repository.fetch(userID: "user", ownerKey: OwnerKey.demo, day: "2026-11-29", occasion: .office))
    }

    private func sampleLook(_ intent: StylingIntent, name: String, saved: Bool = false, worn: Bool = false) -> DailyLook {
        DailyLook(
            id: UUID(),
            intent: intent,
            name: name,
            occasion: .everyday,
            styleTags: [],
            pieces: [OutfitPieceRef(id: UUID(), itemID: UUID(), role: .top, order: 0, isLocked: false, itemName: name)],
            explanation: name,
            palette: [],
            layering: nil,
            weatherNote: nil,
            missingCategories: [],
            source: saved || worn ? .local : .gemini,
            feedback: nil,
            isSaved: saved,
            wornAt: worn ? .now : nil
        )
    }

    private func demoItems() throws -> [ClothingItem] {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        return try DemoCatalog.load().items.map { $0.makeRecord(baseDate: base) }
    }

    private func sample(
        name: String,
        category: ClothingCategory,
        subcategory: ClothingSubcategory,
        color: String,
        wear: Int,
        created: Date
    ) -> ClothingItem {
        var item = ClothingItem.draft(source: .manual)
        item.name = name
        item.category = category
        item.subcategory = subcategory
        item.primaryColor = color
        item.wearCount = wear
        item.createdAt = created
        item.status = .active
        return item
    }
}
