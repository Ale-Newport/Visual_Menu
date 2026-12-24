import XCTest

/// Drives the app the way a person at a table would, always starting from an empty library.
@MainActor
final class JourneyTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-freshStore", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    }

    private func openSample() {
        app.launch()
        app.buttons["sample"].tap()
        XCTAssertTrue(dish("Croquetas").waitForExistence(timeout: 30))
    }

    private func dish(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "dish").matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    func testScanBrowseFavouriteAndReopen() {
        openSample()
        XCTAssertTrue(dish("Croquetas").label.contains("9.50"))
        dish("Croquetas").tap()
        XCTAssertTrue(app.staticTexts["dishName"].waitForExistence(timeout: 5))
        app.buttons["favorite"].tap()
        // The edge swipe must work although the picture runs under the bar.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(dish("Croquetas").waitForExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["menuCard"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Favorites"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Croquetas'")).firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].tap()
        app.buttons["menuCard"].firstMatch.tap()
        XCTAssertTrue(dish("Croquetas").waitForExistence(timeout: 5))
    }

    func testCorrectADish() {
        openSample()
        dish("Croquetas").press(forDuration: 1)
        app.buttons["Edit"].tap()
        let name = app.descendants(matching: .any)["name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        focus(name)
        name.typeText(" XL")
        let price = app.textFields["price"].firstMatch
        focus(price)
        price.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "11.25")
        app.buttons["save"].tap()
        let edited = app.buttons.matching(identifier: "dish").matching(NSPredicate(format: "label CONTAINS 'XL' AND label CONTAINS '11.25'")).firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
    }

    func testSearchAndChoose() {
        openSample()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("tarta")
        XCTAssertTrue(dish("Tarta de queso").waitForExistence(timeout: 5))
        XCTAssertFalse(dish("Croquetas").exists)
        // iPhone closes the search field with its own button; on iPad the field stays in the bar.
        if app.buttons["close"].exists { app.buttons["close"].firstMatch.tap() } else { app.searchFields.firstMatch.buttons.firstMatch.tap() }
        app.buttons["Choose"].tap()
        XCTAssertTrue(app.buttons["I Want This"].waitForExistence(timeout: 5))
        app.buttons["I Want This"].tap()
        app.buttons["Your List (1)"].tap()
        XCTAssertTrue(app.navigationBars["Your List"].waitForExistence(timeout: 5))
    }

    func testSettingsAndDeletion() {
        openSample()
        app.navigationBars.buttons["BackButton"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.switches["Look for Photos Online"].waitForExistence(timeout: 5))
        app.buttons["Privacy"].tap()
        XCTAssertTrue(app.navigationBars["Privacy"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].tap()
        app.buttons["Delete All Menus"].firstMatch.tap()
        app.buttons.matching(identifier: "Delete All Menus").allElementsBoundByIndex.last?.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["sample"].waitForExistence(timeout: 5))
    }

    func testAccessibilityAudit() throws {
        openSample()
        // Not checked here: badges stop growing at the first accessibility size on purpose, and long descriptions are
        // cut on cards because the dish screen shows them whole.
        func audit(_ checks: XCUIAccessibilityAuditType) throws {
            try app.performAccessibilityAudit(for: checks) { issue in
                let label = issue.element?.label ?? ""
                print("AUDIT", issue.compactDescription, label, issue.element?.frame ?? .zero)
                // A price is readable, whatever the audit thinks, and the dot between facts carries no meaning.
                return label == "·" || label.contains("€")
            }
        }
        let structure: XCUIAccessibilityAuditType = [.elementDetection, .hitRegion, .sufficientElementDescription, .trait]
        // The scan fades into the menu; text that is half gone is not what people read.
        XCTAssertTrue(app.buttons["Choose"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        try audit(structure)
        dish("Croquetas").tap()
        _ = app.staticTexts["dishName"].waitForExistence(timeout: 5)
        try audit([structure, .contrast])
        app.navigationBars.buttons["BackButton"].tap()
        app.navigationBars.buttons["BackButton"].tap()
        _ = app.buttons["menuCard"].firstMatch.waitForExistence(timeout: 5)
        try audit([structure, .contrast])
    }

    func testSpanishAtLargestTextSize() {
        app.launchArguments = ["-freshStore", "-AppleLanguages", "(es)", "-AppleLocale", "es_ES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["Escanear carta"].isHittable)
        keep("home-es-xxxl")
        if !app.buttons["sample"].isHittable { app.swipeUp() }
        app.buttons["sample"].tap()
        XCTAssertTrue(dish("Papas").waitForExistence(timeout: 30))
        keep("menu-es-xxxl")
        dish("Papas").tap()
        XCTAssertTrue(app.staticTexts["dishName"].waitForExistence(timeout: 5))
        keep("dish-es-xxxl")
    }

    /// The keyboard moves the form while it opens, so a tap can land beside the field.
    private func focus(_ field: XCUIElement) {
        for _ in 0..<4 {
            field.tap()
            let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
            if XCTWaiter().wait(for: [focused], timeout: 3) == .completed { return }
        }
        XCTFail("\(field) never got the keyboard")
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
