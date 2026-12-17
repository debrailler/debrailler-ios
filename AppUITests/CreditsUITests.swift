import XCTest

final class CreditsUITests: XCTestCase {
    @MainActor
    func testCreditsReachDatasetLinksAndOfflineNotices() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings", "--ui-test-reader"]
        app.launch()
        app.buttons["settingsButton"].tap()
        let credits = app.descendants(matching: .any)["creditsRow"].firstMatch
        if !credits.isHittable { app.swipeUp() }
        XCTAssertTrue(credits.waitForExistence(timeout: 5))
        credits.tap()
        XCTAssertTrue(app.navigationBars["Credits"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["creditAngelina"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["creditDSBI"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["creditLiblouis"].firstMatch.exists)
        app.descendants(matching: .any)["openSourceLicenses"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Open-source licenses"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["license-opencv"].firstMatch.exists)
        app.descendants(matching: .any)["license-liblouis"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["licenseText"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["licenseText"].label.contains("GNU LESSER GENERAL PUBLIC LICENSE"))
    }
}
