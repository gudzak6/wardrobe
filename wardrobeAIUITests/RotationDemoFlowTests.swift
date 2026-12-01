import XCTest

final class RotationDemoFlowTests: XCTestCase {
    func testOnboardingOpensTheDemoWardrobe() {
        let app = XCUIApplication()
        app.launch()

        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 8))
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["2 / 3"].waitForExistence(timeout: 4))
        continueButton.tap()

        let demo = app.buttons["Explore the demo wardrobe"]
        XCTAssertTrue(demo.waitForExistence(timeout: 4))
        demo.tap()

        XCTAssertTrue(app.staticTexts["Demo wardrobe"].waitForExistence(timeout: 10))
        let outfitNames = [
            "Saturday, simplified",
            "Green rugby, black trousers",
            "Navy blazer, light blue",
            "Cream and beige",
            "Cream jacket, grey sweatshirt",
            "Brown corduroy"
        ]
        let outfit = app.staticTexts.matching(NSPredicate(format: "label IN %@", outfitNames)).firstMatch
        XCTAssertTrue(outfit.waitForExistence(timeout: 8))

        let save = app.buttons["Save"]
        if !save.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        save.tap()
        XCTAssertTrue(app.buttons["Saved"].waitForExistence(timeout: 4))

        app.tabBars.buttons["Closet"].tap()
        XCTAssertTrue(app.staticTexts["98 pieces"].waitForExistence(timeout: 6))

        let search = app.searchFields["Search name, brand, or color"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        search.typeText("White T-shirt")
        let tile = app.buttons["White T-shirt, Tops"]
        XCTAssertTrue(tile.waitForExistence(timeout: 4))
        tile.tap()
        XCTAssertTrue(app.staticTexts["White"].waitForExistence(timeout: 4))

        app.tabBars.buttons["AI Stylist"].tap()
        XCTAssertTrue(app.staticTexts["AI Stylist"].waitForExistence(timeout: 4))
        let manual = app.buttons["Build an outfit manually"]
        if !manual.isHittable {
            app.swipeUp()
        }
        manual.tap()
        XCTAssertTrue(app.buttons["Dress me"].waitForExistence(timeout: 4))
    }
}
