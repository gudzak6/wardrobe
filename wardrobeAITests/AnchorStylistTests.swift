import XCTest
@testable import wardrobeAI

@MainActor
final class AnchorStylistTests: XCTestCase {
    func testValidationKeepsAnchorAndDropsInventedLooks() throws {
        let items = try demoItems()
        let anchor = try XCTUnwrap(items.first { $0.role == .top })
        let bottoms = items.filter { $0.role == .bottom }
        let otherTop = try XCTUnwrap(items.first { $0.role == .top && $0.id != anchor.id })
        let payloads = [
            GeminiGateway.AnchorPayload(rank: "best-match", name: "Without anchor", pieces: [
                .init(itemId: otherTop.id.uuidString, role: "top"),
                .init(itemId: bottoms[0].id.uuidString, role: "bottom"),
            ]),
            GeminiGateway.AnchorPayload(rank: "alternative", name: "Invented", pieces: [
                .init(itemId: anchor.id.uuidString, role: "top"),
                .init(itemId: UUID().uuidString, role: "bottom"),
            ]),
            GeminiGateway.AnchorPayload(rank: "creative", name: "Real", pieces: [
                .init(itemId: anchor.id.uuidString, role: "top", pairing: nil),
                .init(itemId: bottoms[0].id.uuidString, role: "top", pairing: "Grounds the color."),
                .init(itemId: "made-up", role: "footwear"),
            ], whyItWorks: "Tonal and easy."),
            GeminiGateway.AnchorPayload(rank: "best-match", name: "Duplicate", pieces: [
                .init(itemId: bottoms[0].id.uuidString, role: "bottom"),
                .init(itemId: anchor.id.uuidString, role: "top"),
            ]),
        ]
        let looks = AnchorStylist().validate(payloads, anchorID: anchor.id, items: items, preference: .casual)
        XCTAssertEqual(looks.count, 1)
        let look = try XCTUnwrap(looks.first)
        XCTAssertEqual(look.rank, .creative)
        XCTAssertEqual(look.source, .gemini)
        XCTAssertEqual(Set(look.itemIDs), [anchor.id, bottoms[0].id])
        XCTAssertEqual(look.pieces.first { $0.itemID == bottoms[0].id }?.role, .bottom)
        XCTAssertEqual(look.pairings[bottoms[0].id], "Grounds the color.")
        XCTAssertTrue(look.pieces.first { $0.itemID == anchor.id }?.isLocked ?? false)
        XCTAssertEqual(look.occasion, .weekend)
    }

    func testRefinementValidationRespectsAvoidedPieces() throws {
        let items = try demoItems()
        let anchor = try XCTUnwrap(items.first { $0.role == .top })
        let bottoms = items.filter { $0.role == .bottom }
        XCTAssertGreaterThanOrEqual(bottoms.count, 2)
        let payload = GeminiGateway.AnchorPayload(rank: "alternative", pieces: [
            .init(itemId: anchor.id.uuidString, role: "top"),
            .init(itemId: bottoms[0].id.uuidString, role: "bottom"),
        ])
        let rejected = AnchorStylist().validate(
            [payload], anchorID: anchor.id, items: items, preference: .aiDecides,
            ranks: [.alternative], keep: [anchor.id], avoid: [bottoms[0].id]
        )
        XCTAssertTrue(rejected.isEmpty)
    }

    func testLocalFallbackIsLabeledAndAlwaysIncludesAnchor() throws {
        let items = try demoItems()
        for anchor in items.filter({ $0.role == .top || $0.role == .bottom }).prefix(4) {
            let looks = AnchorStylist().localLooks(
                anchorID: anchor.id, items: items, preference: .aiDecides, weather: .manual(.mild),
                profile: .empty(), history: PersonalizationPayload(), seed: 1
            )
            XCTAssertFalse(looks.isEmpty, anchor.name)
            XCTAssertEqual(Set(looks.map(\.signature)).count, looks.count)
            XCTAssertEqual(looks.map(\.rank), Array(AnchorLookRank.allCases.prefix(looks.count)))
            for look in looks {
                XCTAssertEqual(look.source, .local)
                XCTAssertTrue(look.itemIDs.contains(anchor.id))
                XCTAssertTrue(look.pieces.contains { $0.role == .top })
                XCTAssertTrue(look.pieces.contains { $0.role == .bottom })
            }
        }
    }

    func testLocalRefineKeepsAnchorAndChangesBottom() throws {
        let items = try demoItems()
        let anchor = try XCTUnwrap(items.first { $0.role == .top })
        let stylist = AnchorStylist()
        let look = try XCTUnwrap(stylist.localLooks(
            anchorID: anchor.id, items: items, preference: .casual, weather: .manual(.mild),
            profile: .empty(), history: PersonalizationPayload(), seed: 2
        ).first)
        let refined = try XCTUnwrap(stylist.refineLocally(
            look, action: .replace(.bottom), anchorID: anchor.id, items: items, weather: .manual(.mild),
            profile: .empty(), others: [], seed: 3
        ))
        XCTAssertTrue(refined.itemIDs.contains(anchor.id))
        XCTAssertNotEqual(refined.pieces.first { $0.role == .bottom }?.itemID, look.pieces.first { $0.role == .bottom }?.itemID)
        XCTAssertEqual(refined.source, .local)
    }

    func testCacheKeyNormalizesNoteAndSeparatesInputs() {
        let anchor = UUID()
        func key(_ preference: StylePreference = .aiDecides, _ note: String = "", band: TemperatureFeel = .mild) -> String {
            PersonalStylistStore.cacheKey(
                owner: "local", anchorID: anchor, preference: preference, instruction: note,
                wardrobeVersion: "v1", day: "2026-11-29", weather: band
            )
        }
        XCTAssertEqual(key(.casual, "  Dinner   tonight "), key(.casual, "dinner tonight"))
        XCTAssertNotEqual(key(.casual), key(.work))
        XCTAssertNotEqual(key(.casual, "dinner"), key(.casual))
        XCTAssertNotEqual(key(band: .cold), key(band: .mild))
        XCTAssertNotEqual(
            PersonalStylistStore.cacheKey(owner: "local", anchorID: anchor, preference: .casual, instruction: "", wardrobeVersion: "v1", day: "2026-11-29", weather: .mild, style: "preppy"),
            PersonalStylistStore.cacheKey(owner: "local", anchorID: anchor, preference: .casual, instruction: "", wardrobeVersion: "v1", day: "2026-11-29", weather: .mild, style: "minimal")
        )
    }

    func testStylingSourceAndDraft() throws {
        let items = try demoItems()
        let anchor = try XCTUnwrap(items.first { $0.role == .top })
        var looks = AnchorStylist().localLooks(
            anchorID: anchor.id, items: items, preference: .work, weather: .manual(.cool),
            profile: .empty(), history: PersonalizationPayload(), seed: 0
        )
        let styling = AnchorStyling(
            anchorID: anchor.id, preference: .work, instruction: "", analysis: nil, looks: looks, limitation: nil,
            weather: .manual(.cool), generatedAt: .now, wardrobeVersion: "v1", model: nil
        )
        XCTAssertEqual(styling.source, .local)
        looks[0].source = .gemini
        var mixed = styling
        mixed.looks = looks
        XCTAssertEqual(mixed.source, looks.count > 1 ? .mixed : .gemini)
        let draft = looks[0].draft
        XCTAssertEqual(draft.pieces.map(\.itemID), looks[0].itemIDs)
        XCTAssertEqual(draft.id, looks[0].id)

        let data = try JSONEncoder().encode(styling)
        XCTAssertEqual(try JSONDecoder().decode(AnchorStyling.self, from: data), styling)
    }

    private func demoItems() throws -> [ClothingItem] {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        return try DemoCatalog.load().items.map { $0.makeRecord(baseDate: base) }
    }
}
