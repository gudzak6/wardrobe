import XCTest
@testable import wardrobeAI

final class WardrobeSimilarityTests: XCTestCase {
    func testSameCategoryColorAndFitScoreHigherThanAPartialMatch() {
        let product = jeans()
        let twin = piece("Twin", category: .bottoms, subcategory: .jeans, color: "Blue", fit: "Slim", material: "Denim", formality: .casual, tags: ["classic"])
        let other = piece("Other", category: .bottoms, subcategory: .jeans, color: "Black", fit: "Regular", material: "Cotton", formality: .casual, tags: ["classic"])
        let matches = WardrobeSimilarity.similar(to: product, in: [other, twin])
        XCTAssertEqual(matches.map(\.itemID), [twin.id, other.id])
        XCTAssertEqual(matches[0].score, 1, accuracy: 0.001)
        XCTAssertEqual(matches[0].matchingAttributes, ["Category", "Subcategory", "Color", "Fit", "Formality", "Style", "Material"])
        XCTAssertFalse(matches[1].matchingAttributes.contains("Color"))
        XCTAssertFalse(matches[1].matchingAttributes.contains("Fit"))
        XCTAssertFalse(matches[1].matchingAttributes.contains("Material"))
        XCTAssertEqual(matches[1].score, 0.45, accuracy: 0.001)
    }

    func testMissingColorIsNotTreatedAsAMatch() {
        var product = jeans()
        product.color = ""
        let twin = piece("Twin", category: .bottoms, subcategory: .jeans, color: "Navy", fit: "Slim", material: "Denim", formality: .casual, tags: ["classic"])
        let match = WardrobeSimilarity.similar(to: product, in: [twin])[0]
        XCTAssertFalse(match.matchingAttributes.contains("Color"))
        XCTAssertEqual(match.score, 0.75, accuracy: 0.001)
    }

    func testOtherCategoriesAreExcludedAndTheListStopsAtFive() {
        var wardrobe = (1...6).map { index in
            piece("Jean \(index)", category: .bottoms, subcategory: .jeans, color: "Navy", fit: "Slim", material: "Denim", formality: .casual, tags: ["classic"])
        }
        wardrobe.append(piece("Shirt", category: .tops, subcategory: .buttonDown, color: "Navy", fit: "Slim", material: "Cotton", formality: .casual, tags: ["classic"]))
        let matches = WardrobeSimilarity.similar(to: jeans(), in: wardrobe)
        XCTAssertEqual(matches.count, 5)
        XCTAssertFalse(matches.contains { $0.itemID == wardrobe.last?.id })
    }

    func testUnknownCategoryDoesNotMatchEverything() {
        let shirt = piece("Shirt", category: .tops, subcategory: .tShirt, color: "White")
        XCTAssertTrue(WardrobeSimilarity.similar(to: ProspectiveProduct(), in: [shirt]).isEmpty)
    }

    func testCompatiblePiecesComeFromOtherCategories() {
        let shirt = piece("Shirt", category: .tops, subcategory: .buttonDown, color: "White", formality: .casual)
        let sneaker = piece("Sneaker", category: .shoes, subcategory: .sneakers, color: "White", formality: .casual)
        let otherJean = piece("Other jean", category: .bottoms, subcategory: .jeans, color: "Navy")
        let compatible = WardrobeSimilarity.compatible(to: jeans(), in: [shirt, sneaker, otherJean])
        XCTAssertEqual(Set(compatible.map(\.id)), Set([shirt.id, sneaker.id]))
    }

    func testDistributionCountsEmptyCategoriesWithoutInventingColors() {
        let shirt = piece("Shirt", category: .tops, subcategory: .tShirt, color: "Navy")
        let spread = WardrobeSimilarity.distribution([shirt])
        XCTAssertEqual(spread.categoryCounts["tops"], 1)
        XCTAssertEqual(spread.colorCounts["blue"], 1)
        XCTAssertTrue(spread.emptyCategories.contains("shoes"))
        XCTAssertFalse(spread.emptyCategories.contains("tops"))
    }

    private func jeans() -> ProspectiveProduct {
        var product = ProspectiveProduct()
        product.name = "Slim jeans"
        product.category = .bottoms
        product.subcategory = .jeans
        product.color = "Navy"
        product.fit = "Slim"
        product.material = "Denim"
        product.formality = .casual
        product.styleTags = ["classic"]
        return product
    }

    private func piece(
        _ name: String,
        category: ClothingCategory,
        subcategory: ClothingSubcategory,
        color: String? = nil,
        fit: String? = nil,
        material: String? = nil,
        formality: Formality? = nil,
        tags: [String] = []
    ) -> ClothingItem {
        var item = ClothingItem.draft(source: .manual)
        item.name = name
        item.category = category
        item.subcategory = subcategory
        item.primaryColor = color
        item.fit = fit
        item.material = material
        item.formality = formality
        item.styleTags = tags
        return item
    }
}
