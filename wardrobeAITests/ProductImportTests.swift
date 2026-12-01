import SwiftData
import XCTest
@testable import wardrobeAI

@MainActor
final class ProductImportTests: XCTestCase {
    private let page = URL(string: "https://shop.example/products/oxford")!

    func testJSONLDBeatsOpenGraphAndKeepsVariantColor() {
        let html = """
        <html><head>
        <script type="application/ld+json">
        {
          "@context": "https://schema.org",
          "@graph": [
            { "@type": "Organization", "name": "Shop" },
            {
              "@type": "ProductGroup",
              "name": "Oxford Shirt",
              "description": "A washed cotton oxford.",
              "brand": { "@id": "#brand" },
              "image": "https://cdn.example.com/oxford.jpg",
              "offers": { "@type": "AggregateOffer", "lowPrice": "1.299,00", "priceCurrency": "EUR" },
              "hasVariant": {
                "@type": "Product",
                "color": "Navy",
                "image": [{ "@type": "ImageObject", "url": "https://cdn.example.com/oxford.jpg" }]
              }
            },
            { "@type": "Brand", "@id": "#brand", "name": "Everlane" }
          ]
        }
        </script>
        <meta property="og:title" content="Wrong name | Shop" />
        <meta property="og:image" content="/extra.jpg" />
        </head></html>
        """
        let product = ProductPageParser.parse(html: html, baseURL: page)
        XCTAssertEqual(product.name, "Oxford Shirt")
        XCTAssertEqual(product.brand, "Everlane")
        XCTAssertEqual(product.color, "Navy")
        XCTAssertEqual(product.description, "A washed cotton oxford.")
        XCTAssertEqual(product.price, 1299)
        XCTAssertEqual(product.currency, "EUR")
        XCTAssertEqual(product.images.map(\.url.absoluteString), [
            "https://cdn.example.com/oxford.jpg",
            "https://shop.example/extra.jpg"
        ])
        XCTAssertEqual(product.images[0].color, "Navy")
    }

    func testOpenGraphFillsAPageWithoutJSONLD() {
        let html = """
        <html><head>
        <title>Linen Shirt | Arket</title>
        <meta property="og:site_name" content="Arket" />
        <meta content="A light shirt." property="og:description" />
        <meta property="og:image" content="https://cdn.example.com/linen.jpg" />
        <meta property="product:brand" content="Arket" />
        <meta property="product:price:amount" content="45.00" />
        <meta property="product:color" content="White" />
        </head><body></body></html>
        """
        let product = ProductPageParser.parse(html: html, baseURL: page)
        XCTAssertEqual(product.name, "Linen Shirt")
        XCTAssertEqual(product.brand, "Arket")
        XCTAssertEqual(product.color, "White")
        XCTAssertEqual(product.description, "A light shirt.")
        XCTAssertEqual(product.price, 45)
        XCTAssertEqual(product.images.map(\.url.absoluteString), ["https://cdn.example.com/linen.jpg"])
    }

    func testEmptyPageHasNoProduct() {
        let product = ProductPageParser.parse(html: "<html><head><title>Home</title></head></html>", baseURL: page)
        XCTAssertFalse(product.hasUsefulDetail)
    }

    func testLinksRejectPrivateDestinationsAndAcceptProductURLs() {
        XCTAssertEqual(rejection("https://127.0.0.1/a"), "That link points at a private network.")
        XCTAssertEqual(rejection("https://10.0.0.8/a"), "That link points at a private network.")
        XCTAssertEqual(rejection("https://192.168.1.4/item"), "That link points at a private network.")
        XCTAssertEqual(rejection("https://169.254.169.254/latest"), "That link points at a private network.")
        XCTAssertEqual(rejection("http://localhost/a"), "That link points at a private network.")
        XCTAssertEqual(rejection("http://[::1]/a"), "That link points at a private network.")
        XCTAssertEqual(rejection("https://printer.local/a"), "That link points at a private network.")
        XCTAssertEqual(rejection("https://user:pass@shop.example/a"), "Enter a product page link.")
        XCTAssertEqual(rejection("ftp://shop.example/a"), "Use an http or https link.")
        XCTAssertEqual(rejection("https://shop.example:8080/a"), "Use an http or https link.")
        XCTAssertEqual(rejection("not a link"), "Enter a product page link.")
        guard case .allowed(let url) = ProductURLPolicy.decide("https://Shop.example/p/1#color") else {
            return XCTFail("Expected a public product link")
        }
        XCTAssertEqual(url.absoluteString, "https://shop.example/p/1")
    }

    func testQRCodeUsesOnlyAPublicProductLink() {
        XCTAssertEqual(
            ProductURLPolicy.productLink(in: "see https://shop.example/p/1.")?.absoluteString,
            "https://shop.example/p/1"
        )
        XCTAssertNil(ProductURLPolicy.productLink(in: "SKU 9912"))
        XCTAssertNil(ProductURLPolicy.productLink(in: "http://192.168.1.9/item"))
    }

    func testBlockedPageIsNotRequestedAgain() async {
        ProductImportService.resetForTests()
        let url = URL(string: "https://blocked.example/p/1")!
        ProductImportService.noteUnavailable(url, final: nil)
        let outcome = await ProductImportService.importPage(url.absoluteString)
        XCTAssertEqual(outcome, .unavailable(ProductImportService.unavailableMessage))
    }

    func testRetailerFactsWinAndMissingStyleIsFilled() {
        var draft = ImportedClothing.draft(
            source: .productLink,
            url: page,
            product: ParsedProduct(
                name: "Oxford Shirt",
                brand: "Everlane",
                color: "Navy",
                description: "A washed cotton oxford.",
                price: 68,
                currency: "USD",
                images: []
            ),
            color: "Navy"
        )
        let analysis = GeminiGateway.Analysis(
            name: "Guessed shirt",
            brand: "Guessed",
            category: "Outerwear",
            subcategory: "Jacket",
            primaryColor: "Red",
            secondaryColors: ["white"],
            pattern: "Solid",
            material: nil,
            fit: "Regular",
            styleClassifications: ["Minimal"],
            formality: "Casual",
            seasons: ["Fall"],
            warmth: "Warm",
            compatibleColors: ["grey"],
            stylingDescription: "A short jacket.",
            analysisConfidence: 0.4
        )
        let item = GeminiGateway.mergingRetailerPreferred(analysis, into: draft)
        XCTAssertEqual(item.name, "Oxford Shirt")
        XCTAssertEqual(item.brand, "Everlane")
        XCTAssertEqual(item.primaryColor, "Navy")
        XCTAssertEqual(item.visualDescription, "A washed cotton oxford.")
        XCTAssertEqual(item.purchasePrice, 68)
        XCTAssertEqual(item.productURL, page.absoluteString)
        XCTAssertEqual(item.category, .outerwear)
        XCTAssertEqual(item.subcategory, .jacket)
        XCTAssertEqual(item.fit, "Regular")
        XCTAssertEqual(item.styleTags, ["minimal"])
        XCTAssertEqual(item.formality, .casual)
        XCTAssertEqual(item.seasons, [.autumn])
        XCTAssertEqual(item.warmth, .warm)
        XCTAssertFalse(item.inferredFields.contains("name"))
        XCTAssertFalse(item.inferredFields.contains("brand"))
        XCTAssertFalse(item.inferredFields.contains("primaryColor"))
        XCTAssertTrue(item.inferredFields.contains("category"))
        XCTAssertTrue(item.inferredFields.contains("fit"))
        draft.visualDescription = nil
        let filled = GeminiGateway.mergingRetailerPreferred(analysis, into: draft)
        XCTAssertEqual(filled.visualDescription, "A short jacket.")
    }

    func testReplacementKeepsIdentityAndOriginalPhotograph() {
        var item = ClothingItem.draft(source: .camera)
        item.name = "Coat"
        item.brand = "Arket"
        item.wearCount = 3
        item.imagePath = "damaged.jpg"
        item.primaryColor = "Camel"
        let once = ProductImageReplacement.applying(
            imagePath: "retail.jpg",
            productURL: "https://shop.example/coat",
            to: item
        )
        XCTAssertEqual(once.id, item.id)
        XCTAssertEqual(once.name, "Coat")
        XCTAssertEqual(once.brand, "Arket")
        XCTAssertEqual(once.primaryColor, "Camel")
        XCTAssertEqual(once.wearCount, 3)
        XCTAssertEqual(once.originalImage, "damaged.jpg")
        XCTAssertEqual(once.imagePath, "retail.jpg")
        XCTAssertEqual(once.productURL, "https://shop.example/coat")
        let twice = ProductImageReplacement.applying(
            imagePath: "other.jpg",
            productURL: "https://shop.example/coat-2",
            to: once
        )
        XCTAssertEqual(twice.originalImage, "damaged.jpg")
        XCTAssertEqual(twice.imagePath, "other.jpg")
        XCTAssertEqual(twice.wearCount, 3)
        item.originalImage = "bundle.jpg"
        let preserved = ProductImageReplacement.applying(imagePath: "retail.jpg", productURL: "https://shop.example/coat", to: item)
        XCTAssertEqual(preserved.originalImage, "bundle.jpg")
    }

    func testSavedGarmentKeepsProductURLOutfitAndWearHistory() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Persistence.schema, configurations: [configuration])
        let context = container.mainContext
        let repository = SwiftDataClothingRepository(context: context)
        var item = ClothingItem.draft(source: .library)
        item.name = "Oxford"
        item.brand = "Everlane"
        item.wearCount = 4
        item.imagePath = "damaged.jpg"
        item.primaryColor = "White"
        item.productURL = "https://shop.example/oxford"
        try repository.upsert(item)

        let outfit = OutfitRecord(
            id: UUID(),
            ownerKey: OwnerKey.local,
            name: "Work",
            occasionRaw: Occasion.office.rawValue,
            style: "",
            explanation: "",
            layering: nil,
            adjustments: nil,
            isFavorite: false,
            isDemo: false,
            createdAt: .now,
            updatedAt: .now
        )
        context.insert(outfit)
        let clothing = try context.fetch(FetchDescriptor<ClothingRecord>()).first { $0.id == item.id }
        let piece = OutfitPieceRecord(
            id: UUID(),
            clothingID: item.id,
            itemNameSnapshot: item.name,
            roleRaw: ClothingRole.top.rawValue,
            displayOrder: 0,
            isLocked: false
        )
        piece.outfit = outfit
        piece.clothing = clothing
        context.insert(piece)
        let wear = WearRecord(id: UUID(), ownerKey: OwnerKey.local, wornOn: .now)
        wear.outfit = outfit
        context.insert(wear)
        try context.save()

        let stored = try XCTUnwrap(repository.fetchAll().first { $0.id == item.id })
        let replaced = ProductImageReplacement.applying(
            imagePath: "retail.jpg",
            productURL: "https://shop.example/oxford",
            to: stored
        )
        try repository.upsert(replaced)

        let again = try XCTUnwrap(repository.fetchAll().first { $0.id == item.id })
        XCTAssertEqual(again.id, item.id)
        XCTAssertEqual(again.name, "Oxford")
        XCTAssertEqual(again.brand, "Everlane")
        XCTAssertEqual(again.primaryColor, "White")
        XCTAssertEqual(again.wearCount, 4)
        XCTAssertEqual(again.originalImage, "damaged.jpg")
        XCTAssertEqual(again.imagePath, "retail.jpg")
        XCTAssertEqual(again.productURL, "https://shop.example/oxford")
        XCTAssertEqual(try context.fetch(FetchDescriptor<OutfitPieceRecord>()).map(\.clothingID), [item.id])
        XCTAssertEqual(try context.fetch(FetchDescriptor<WearRecord>()).count, 1)
    }

    func testCropRectStaysInsideTheImage() {
        let full = CropMath.pixelRect(pixelSize: CGSize(width: 100, height: 200), unit: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(full, CGRect(x: 0, y: 0, width: 100, height: 200))
        let middle = CropMath.pixelRect(pixelSize: CGSize(width: 100, height: 200), unit: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        XCTAssertEqual(middle, CGRect(x: 25, y: 50, width: 50, height: 100))
        let shoved = CropMath.clamped(CGRect(x: 0.9, y: -1, width: 0.5, height: 0.01))
        XCTAssertGreaterThanOrEqual(shoved.minX, 0)
        XCTAssertGreaterThanOrEqual(shoved.minY, 0)
        XCTAssertLessThanOrEqual(shoved.maxX, 1)
        XCTAssertLessThanOrEqual(shoved.maxY, 1)
        XCTAssertGreaterThanOrEqual(shoved.width, 0.12)
    }

    func testShoppingPhotoReadsTheJeanPrintedOnThePage() {
        let lines = ["BEST SELLER", "The 1991 Loose Straight Jean", "Rinse", "SELECT SIZE"]
        let product = ShoppingPhotoText.product(from: lines)
        XCTAssertEqual(product?.name, "The 1991 Loose Straight Jean")
        XCTAssertEqual(product?.category, .bottoms)
        XCTAssertEqual(product?.subcategory, .jeans)
        XCTAssertEqual(product?.color, "Rinse")
        XCTAssertNil(product?.price)
        let unread = ProspectiveProduct.from(item: ClothingItem.draft(source: .screenshot))
        XCTAssertNil(unread.category)
        XCTAssertEqual(unread.name, "")
    }

    func testHollisterLinkKeepsTheSweaterNameWithoutAPrice() {
        let url = URL(string: "https://www.hollisterco.com/shop/us/p/boxy-textural-crew-sweater-63938321?seq=03&utm_source=googleshopping")!
        let product = ProductLinkIdentity.product(from: url)
        XCTAssertEqual(product?.name, "Boxy Textural Crew Sweater")
        XCTAssertEqual(product?.brand, "Hollister")
        XCTAssertEqual(product?.category, .tops)
        XCTAssertEqual(product?.subcategory, .sweater)
        XCTAssertNil(product?.price)
        XCTAssertEqual(product?.color, "")
        XCTAssertTrue(product?.recoveredFromLink == true)
        let category = URL(string: "https://www.hollisterco.com/shop/us/mens-tops")!
        XCTAssertNil(ProductLinkIdentity.product(from: category))
    }

    func testGarmentNameUsesTheProductTitleAndDoesNotGuessAPrice() {
        XCTAssertEqual(GarmentName.classify("Oxford Shirt")?.category, .tops)
        XCTAssertEqual(GarmentName.classify("Oxford Shirt")?.subcategory, .buttonDown)
        XCTAssertEqual(GarmentName.classify("Slim jeans")?.subcategory, .jeans)
        XCTAssertNil(GarmentName.classify("Everyday essential"))
    }

    private func rejection(_ raw: String) -> String? {
        if case .rejected(let message) = ProductURLPolicy.decide(raw) { return message }
        return nil
    }
}
