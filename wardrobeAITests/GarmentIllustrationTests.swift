import SwiftData
import SwiftUI
import XCTest
@testable import wardrobeAI

@MainActor
final class GarmentIllustrationTests: XCTestCase {
    func testDrawnTemplatesParse() throws {
        for kind in GarmentKind.allCases {
            guard let name = kind.templateName else { continue }
            let template = try XCTUnwrap(GarmentTemplates.template(named: name), name)
            XCTAssertTrue(template.shapes.contains { $0.role == "body" }, name)
        }
    }

    func testVariantsFollowTraits() throws {
        let shirt = try XCTUnwrap(GarmentTemplates.template(named: "garment-button-down"))
        let long = shirt.shapes(for: ["sleeve": "long", "collar": "point"])
        let short = shirt.shapes(for: ["sleeve": "short", "collar": "camp"])
        XCTAssertGreaterThan(long.count, short.count)
        XCTAssertFalse(short.contains { $0.conditions["sleeve"] == ["long"] })
        XCTAssertTrue(long.contains { $0.conditions["collar"]?.contains("point") == true })
    }

    func testPathParserHandlesRelativeCommands() {
        let path = SVGPath.parse("m10,10 l20,0 v20 h-20 z")
        XCTAssertEqual(path.boundingRect, CGRect(x: 10, y: 10, width: 20, height: 20))
    }

    func testStyleUsesInventoryAttributes() throws {
        var item = ClothingItem.draft(source: .manual)
        item.name = "Blue and White Striped Short Sleeve Button-Down Shirt"
        item.subcategory = .buttonDown
        item.colorHex = "#89A5C1"
        item.secondaryColors = ["White"]
        item.pattern = "Stripe"
        item.collarType = "Button-down collar"
        item.sleeveLength = "Short sleeve"
        item.fit = "Slim Fit"
        let style = try XCTUnwrap(GarmentStyle(item: item))
        XCTAssertEqual(style.kind, .buttonDown)
        XCTAssertEqual(style.pattern, .stripe)
        XCTAssertEqual(style.traits["sleeve"], "short")
        XCTAssertEqual(style.traits["collar"], "buttondown")
        XCTAssertEqual(style.fitScale, 0.94)
        XCTAssertEqual(style.base, RGB(hex: "#89A5C1"))
    }

    func testClassificationUsesCollarAndName() {
        var camp = ClothingItem.draft(source: .manual)
        camp.name = "Olive Camp Collar Shirt"
        camp.subcategory = .tShirt
        camp.collarType = "Camp collar"
        XCTAssertEqual(GarmentKind.classify(camp), .buttonDown)

        var coat = ClothingItem.draft(source: .manual)
        coat.name = "Brown Herringbone Double-Breasted Coat"
        coat.category = .outerwear
        coat.subcategory = .coat
        XCTAssertEqual(GarmentKind.classify(coat), .overcoat)
        XCTAssertEqual(GarmentStyle(item: coat)?.traits["breasted"], "double")
    }

    func testDisplayModeFallsBackAndRemembersChoice() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "garment-display-tests"))
        defaults.removePersistentDomain(forName: "garment-display-tests")
        let preferences = GarmentDisplayPreferences(defaults: defaults)

        var item = ClothingItem.draft(source: .manual)
        item.name = "Navy Chinos"
        item.category = .bottoms
        item.subcategory = .chinos
        XCTAssertEqual(preferences.modes(for: item), [.illustration])
        XCTAssertEqual(preferences.mode(for: item), .illustration)

        preferences.set(.original, for: item.id)
        XCTAssertEqual(preferences.mode(for: item), .illustration, "Unavailable choices fall back")

        item.imagePath = "user-photo.jpg"
        XCTAssertEqual(preferences.mode(for: item), .original)
        XCTAssertFalse(preferences.modes(for: item).contains(.cutout), "A replaced photo has no cutout")
        XCTAssertEqual(GarmentDisplayPreferences(defaults: defaults).choice(for: item.id), .original)
        XCTAssertEqual(preferences.mode(for: item, context: .browse), .original, "A chosen display overrides the browse default")
    }

    func testPhotoItemsShowTheirPhotoWhenBrowsing() throws {
        XCTAssertEqual(GarmentDisplayPreferences.photoItemIDs.count, 56)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "garment-photo-tests"))
        defaults.removePersistentDomain(forName: "garment-photo-tests")
        let preferences = GarmentDisplayPreferences(defaults: defaults)
        let container = try ModelContainer(for: Persistence.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let knownKey = "wardrobe.personalKnownIDs.v1"
        let known = UserDefaults.standard.object(forKey: knownKey)
        UserDefaults.standard.removeObject(forKey: knownKey)
        defer { UserDefaults.standard.set(known, forKey: knownKey) }
        try PersonalWardrobeSeeder(context: container.mainContext).seedIfNeeded()
        let items = try SwiftDataClothingRepository(context: container.mainContext).fetchAll()

        let photoItems = items.filter { GarmentDisplayPreferences.photoItemIDs.contains($0.id) }
        XCTAssertEqual(photoItems.count, 56, "Every listed id is a real closet piece")
        for item in photoItems {
            let expected: GarmentDisplayMode = GarmentDisplayPreferences.stockFilenames[item.id] == nil ? .cutout : .stock
            XCTAssertEqual(preferences.mode(for: item, context: .browse), expected, item.name)
        }
        let others = items.filter {
            !GarmentDisplayPreferences.photoItemIDs.contains($0.id)
                && GarmentDisplayPreferences.stockFilenames[$0.id] == nil
                && GarmentIllustration.isAvailable(for: $0)
        }
        XCTAssertFalse(others.isEmpty)
        for item in others {
            XCTAssertEqual(preferences.mode(for: item, context: .browse), .illustration, item.name)
        }

        XCTAssertEqual(GarmentDisplayPreferences.stockFilenames.count, 79)
        let stockItems = items.filter { GarmentDisplayPreferences.stockFilenames[$0.id] != nil }
        XCTAssertEqual(stockItems.count, 79, "Every stock photo belongs to a real closet piece")
        for item in stockItems {
            XCTAssertEqual(preferences.mode(for: item, context: .browse), .stock, item.name)
            preferences.set(.original, for: item.id)
            XCTAssertEqual(preferences.mode(for: item, context: .browse), .original, "A choice overrides the stock photo")
        }
    }

    /// Writes photo and illustration contact sheets when RENDER_DIR is set.
    func testRenderContactSheets() throws {
        guard let directory = ProcessInfo.processInfo.environment["RENDER_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_RENDER_DIR to write contact sheets.")
        }
        let container = try ModelContainer(for: Persistence.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let knownKey = "wardrobe.personalKnownIDs.v1"
        let known = UserDefaults.standard.object(forKey: knownKey)
        UserDefaults.standard.removeObject(forKey: knownKey)
        defer { UserDefaults.standard.set(known, forKey: knownKey) }
        try PersonalWardrobeSeeder(context: container.mainContext).seedIfNeeded()
        let items = try SwiftDataClothingRepository(context: container.mainContext).fetchAll()
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        for kind in GarmentKind.allCases where kind.templateName != nil {
            let matches = items.filter { GarmentKind.classify($0) == kind }.sorted { $0.name < $1.name }
            guard !matches.isEmpty else { continue }
            let sheet = ContactSheet(title: kind.title, items: matches)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.uiImage)
            try XCTUnwrap(image.pngData()).write(to: URL(fileURLWithPath: directory).appending(path: "\(kind.rawValue).png"))
        }
        let jeans = items.filter { GarmentKind.classify($0) == .jeans }.sorted { $0.name < $1.name }
        if let grey = jeans.first(where: { $0.name == "Grey Jeans" }) {
            let preferences = GarmentDisplayPreferences.shared
            let previous = preferences.choice(for: grey.id)
            preferences.set(.illustration, for: grey.id)
            defer { preferences.set(previous, for: grey.id) }
            let screen = ImageRenderer(content: HStack(alignment: .top, spacing: 24) {
                LazyVGrid(columns: [GridItem(.fixed(170), spacing: 16), GridItem(.fixed(170))], spacing: 20) {
                    ForEach(jeans.prefix(4)) { ClothingTile(item: $0) }
                }
                VStack(alignment: .leading, spacing: 12) {
                    GarmentImageView(item: grey, maxPixel: 1400)
                        .aspectRatio(RotationImageRatio.editorial, contentMode: .fit)
                    GarmentDisplayPicker(item: grey)
                }
                .frame(width: 340)
            }
            .padding(20)
            .background(RotationColor.canvas))
            screen.scale = 2
            try XCTUnwrap(screen.uiImage?.pngData()).write(to: URL(fileURLWithPath: directory).appending(path: "integration.png"))
        }

        let samples = Self.samples()
        let renderer = ImageRenderer(content: ContactSheet(title: "Samples for types not in the closet", items: samples, showsPhoto: false))
        renderer.scale = 2
        try XCTUnwrap(renderer.uiImage?.pngData()).write(to: URL(fileURLWithPath: directory).appending(path: "samples.png"))
    }

    private static func samples() -> [ClothingItem] {
        func make(_ name: String, _ category: ClothingCategory, _ subcategory: ClothingSubcategory, _ hex: String, accents: [String] = [], pattern: String = "Solid", collar: String? = nil, sleeve: String? = nil) -> ClothingItem {
            var item = ClothingItem.draft(source: .manual)
            item.name = name
            item.category = category
            item.subcategory = subcategory
            item.colorHex = hex
            item.secondaryColors = accents
            item.pattern = pattern
            item.collarType = collar
            item.sleeveLength = sleeve
            return item
        }
        return [
            make("Navy Rugby Shirt", .tops, .other, "#24365A", accents: ["Cream"]),
            make("Green Striped Rugby Shirt", .tops, .other, "#2F4A3A", accents: ["Cream"], pattern: "Stripe"),
            make("Grey Hooded Sweatshirt", .tops, .sweatshirt, "#8A8F96", pattern: "Heathered"),
            make("Black Zip Hoodie", .tops, .sweatshirt, "#2A2A2C"),
            make("Olive Bomber Jacket", .outerwear, .jacket, "#4E5A3E"),
            make("Navy Double-Breasted Blazer", .outerwear, .blazer, "#2A3459", collar: "Notch lapel"),
            make("Charcoal Pleated Trousers", .bottoms, .trousers, "#3C3F45"),
            make("Khaki Chino Shorts", .bottoms, .chinos, "#C7B48E"),
            make("White Leather Sneakers", .shoes, .sneakers, "#EEEBE4"),
            make("Brown Penny Loafers", .shoes, .loafers, "#5A3A26"),
            make("Tan Suede Boots", .shoes, .boots, "#A47A52"),
            make("Black Leather Boots", .shoes, .boots, "#1E1C1B"),
        ]
    }
}

private struct ContactSheet: View {
    let title: String
    let items: [ClothingItem]
    var showsPhoto = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(.title2, design: .serif))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(250), spacing: 12), count: 4), alignment: .leading, spacing: 16) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            if showsPhoto {
                            Group {
                                if let photo = ClothingThumbnails.image(filename: item.imageFilename, relativePath: nil, imageStore: nil, maxPixel: 400) {
                                    Image(uiImage: photo).resizable().scaledToFit()
                                } else {
                                    Color.gray.opacity(0.2)
                                }
                            }
                            .frame(width: 120, height: 150)
                            }
                            GarmentIllustration(item: item)
                                .padding(4)
                                .frame(width: 120, height: 150)
                        }
                        .background(Color(red: 0.91, green: 0.894, blue: 0.863))
                        Text(item.name).font(.caption.weight(.medium)).lineLimit(2)
                        Text([item.pattern, item.collarType, item.sleeveLength, item.fit, item.texture].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .frame(width: 250, alignment: .leading)
                }
            }
        }
        .padding(20)
        .background(Color(red: 0.965, green: 0.953, blue: 0.925))
    }
}
