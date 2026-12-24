import XCTest

final class CreditsUITests: XCTestCase {
    @MainActor
    func testCreditsReachDatasetLinksAndOfflineNotices() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings"]
        app.launch()
        app.buttons["settingsButton"].tap()
        for (id, title) in [("privacyPolicyLink", "Privacy Policy"), ("supportLink", "Support")] {
            let link = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 5))
            if !link.isHittable { app.swipeUp() }
            XCTAssertTrue(link.isHittable)
            XCTAssertEqual(link.label, title)
        }
        let credits = app.descendants(matching: .any)["creditsRow"].firstMatch
        if !credits.isHittable { app.swipeUp() }
        XCTAssertTrue(credits.waitForExistence(timeout: 5))
        credits.tap()
        XCTAssertTrue(app.navigationBars["Credits"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["creditGitHub"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["creditAngelina"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["creditDSBI"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["creditSignsDataset"].firstMatch.exists)
        let licenses = app.descendants(matching: .any)["openSourceLicenses"].firstMatch
        if !licenses.isHittable { app.swipeUp() }
        XCTAssertTrue(licenses.waitForExistence(timeout: 5))
        licenses.tap()
        XCTAssertTrue(app.navigationBars["Open-source licenses"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["license-debrailler"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["license-models"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["license-opencv"].firstMatch.exists)
        app.descendants(matching: .any)["license-rust"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["rustLicenseArchive"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["licenseText"].label.contains("UNICODE LICENSE V3"))
        app.navigationBars.buttons.firstMatch.tap()
        app.descendants(matching: .any)["license-liblouis"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["liblouisSourceLink"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["licenseText"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["licenseText"].label.contains("GNU LESSER GENERAL PUBLIC LICENSE"))
    }
}
