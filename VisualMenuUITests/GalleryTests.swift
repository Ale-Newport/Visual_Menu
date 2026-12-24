import XCTest

/// Walks through every screen and keeps a picture of each, for design review and for the App Store page.
@MainActor
final class GalleryTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = true
        app = XCUIApplication()
        let language = ProcessInfo.processInfo.environment["GALLERY_LANGUAGE"] ?? "en"
        app.launchArguments = ["-freshStore", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "es" ? "es_ES" : "en_GB"]
    }

    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    private func dish(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "dish").matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func keep(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openSample() {
        app.launch()
        app.buttons["sample"].tap()
        XCTAssertTrue(dish("Croquetas").waitForExistence(timeout: 30))
        // Photos come from the network; give them a moment but do not depend on them.
        Thread.sleep(forTimeInterval: 6)
    }

    func testBrowsing() {
        openSample()
        keep("01-menu")
        app.swipeUp()
        keep("02-menu-scrolled")
        app.swipeDown(velocity: .fast)
        dish("Pulpo").tap()
        keep("03-dish")
        app.buttons["source"].firstMatch.tap()
        keep("04-source")
        app.buttons["Done"].tap()
        app.navigationBars.buttons["BackButton"].tap()
        app.buttons["Choose"].tap()
        keep("05-choose")
        app.buttons["I Want This"].tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["I Want This"].tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["Your List (2)"].tap()
        keep("06-list")
        app.buttons["Done"].tap()
        app.buttons["Close"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        keep("07-menu-landscape")
        dish("Croquetas").tap()
        keep("08-dish-landscape")
        XCUIDevice.shared.orientation = .portrait
        app.navigationBars.buttons["BackButton"].tap()
        app.navigationBars.buttons["BackButton"].tap()
        keep("09-home")
    }

    func testEditing() {
        openSample()
        app.buttons["more"].tap()
        keep("20-more")
        app.buttons["Pages"].tap()
        keep("21-pages")
        app.buttons["Close"].tap()
        app.buttons["more"].tap()
        app.buttons["Menu Details"].tap()
        keep("22-details")
        app.buttons["Done"].tap()
        dish("Croquetas").press(forDuration: 1)
        keep("23-context")
        app.buttons["Edit"].tap()
        keep("24-edit")
        app.buttons["Cancel"].tap()
        dish("Croquetas").press(forDuration: 1)
        app.buttons["Compare"].tap()
        keep("25-compare-pick")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Gazpacho'")).allElementsBoundByIndex.last?.tap()
        keep("26-compare")
        app.buttons["Close"].tap()
        dish("Croquetas").press(forDuration: 1)
        app.buttons["Change Photo"].tap()
        Thread.sleep(forTimeInterval: 4)
        keep("27-photo")
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["filter"].tap()
        keep("28-filter")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        app.navigationBars.buttons["BackButton"].tap()
        app.buttons["Settings"].tap()
        keep("29-settings")
    }
}
