#if !targetEnvironment(simulator)
import XCTest

final class LivePageUITests: XCTestCase {
    @MainActor
    func testGuidedPageReachesReviewWithoutPressingShutter() throws {
        guard ProcessInfo.processInfo.environment["DEBRAILLER_LIVE_PAGE"] == "1" else {
            throw XCTSkip("Requires a person holding the phone above an embossed page.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding"]
        app.launch()
        app.buttons["Scan with camera"].tap()
        let review = app.buttons["Inspect full-size page"]
        let deadline = ContinuousClock.now.advanced(by: .seconds(100))
        var previous = ""
        while !review.exists && ContinuousClock.now < deadline {
            let guidance = app.descendants(matching: .any)["captureGuidance"].firstMatch
            if guidance.exists {
                let instruction = guidance.label
                if instruction != previous { print("Live guidance:", instruction); previous = instruction }
            }
            if review.waitForExistence(timeout: 1) { break }
        }
        XCTAssertTrue(review.exists, "Automatic capture did not reach review. Last guidance: \(previous)")
    }
}
#endif
