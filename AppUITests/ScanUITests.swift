import XCTest

final class ScanUITests: XCTestCase {
    // At accessibility sizes the segmented pickers become menus. Exercise
    // both layouts explicitly, independent of the simulator's saved text size.
    private let segmentedPickerSize = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]

    @MainActor
    func testOnboardingCanBeSkippedAndReplayed() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-reset-onboarding", "--ui-test-reset-settings"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Set up the page"].waitForExistence(timeout: 5))
        app.buttons["Skip"].tap()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Set up the page"].exists)

        app.buttons["Open scan guide"].tap()
        XCTAssertTrue(app.staticTexts["Set up the page"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Open scan guide"].waitForExistence(timeout: 5))

        app.buttons["Open scan guide"].tap()
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Frame all four corners"].waitForExistence(timeout: 5))
        app.buttons["Previous step"].tap()
        XCTAssertTrue(app.staticTexts["Set up the page"].waitForExistence(timeout: 5))
        advanceGuide(in: app)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Check your translation"].exists)
        attachScreenshot("04-home")
    }

    @MainActor
    func testManualDocumentShutterAndSamePhotoRotation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings",
                               "--ui-test-reader", "--ui-test-capture"]
        app.launch()
        app.buttons["Scan with camera"].tap()
        let shutter = app.buttons["Take photo"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        XCTAssertTrue(shutter.isEnabled)
        shutter.tap()
        let picker = app.buttons["pageOrientationPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        app.buttons["90° right"].tap()
        XCTAssertEqual(picker.value as? String, "90° right")
        app.buttons["Translate page"].tap()
        let retry = app.buttons["Review this photo again"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        retry.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, "90° right")
    }

    @MainActor
    func testReviewAndReadShowsTranslationAndExpandableRawBraille() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings", "--ui-test-reader"]
        app.launch()
        XCTAssertTrue(app.buttons["Import from Photos"].exists)
        app.buttons["Open test page"].tap()
        app.buttons["Inspect full-size page"].tap()
        XCTAssertTrue(app.navigationBars["Inspect page"].waitForExistence(timeout: 5))
        app.buttons["Zoom in"].tap()
        app.buttons["Done"].tap()
        app.buttons["Translate page"].tap()
        let translation = app.staticTexts["translatedOutput"]
        let raw = app.staticTexts["rawOutput"]
        XCTAssertTrue(translation.waitForExistence(timeout: 10))
        XCTAssertFalse(raw.exists)
        let code = app.buttons["brailleCode"]
        code.tap()
        app.buttons["Russian"].tap()
        assertText(translation, is: "а б\nц")
        XCTAssertTrue(app.buttons["Share text"].exists)
        app.buttons["Copy text"].tap()
        XCTAssertTrue(app.buttons["Copied"].exists)

        code.tap()
        app.buttons["English"].tap()
        app.buttons["Contracted"].tap()
        assertText(translation, is: "a but\ncan")
        code.tap()
        app.buttons["Chinese"].tap()
        app.buttons["Pinyin"].tap()
        assertText(translation, is: "⠁ ⠃\nci")
        code.tap()
        app.buttons["Chinese"].tap()
        let fallback = app.buttons["Simplified (Pinyin fallback)"]
        if fallback.exists {
            fallback.tap()
            assertText(translation, is: "⠁ ⠃\nci")
        } else {
            app.buttons["Simplified"].tap()
            XCTAssertTrue(translation.waitForExistence(timeout: 10))
        }
        code.tap()
        app.buttons["English"].tap()
        app.buttons["Uncontracted"].tap()
        assertText(translation, is: "a b\nc")
        XCTAssertFalse(raw.exists)
        app.buttons["Raw Braille"].tap()
        assertText(raw, is: "⠁ ⠃\n⠉")
        XCTAssertTrue(app.buttons["Share Braille"].exists)
        app.buttons["Copy Braille"].tap()
        XCTAssertTrue(app.buttons["Copied"].exists)
        XCTAssertTrue(app.buttons["Copy text"].exists)
        app.buttons["Raw Braille"].tap()
        XCTAssertFalse(raw.exists)
        app.buttons["Raw Braille"].tap()
        app.buttons["Scan another page"].tap()
        XCTAssertTrue(app.buttons["Scan with camera"].exists)
        app.buttons["Open test page"].tap()
        app.buttons["Translate page"].tap()
        // New recognitions start with the configured Default Braille code (Russian by default).
        assertText(translation, is: "а б\nц")
        XCTAssertFalse(raw.exists)
    }

    @MainActor
    func testSettingsControlThemeDefaultCodePageTypeAndInterfaceLanguage() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings", "--ui-test-reader"] + segmentedPickerSize
        app.launch()

        XCTAssertTrue(app.staticTexts["Debrailler"].waitForExistence(timeout: 5))
        attachScreenshot("settings-01-home-en-light")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        attachScreenshot("settings-02-settings-en-light")

        // 1. Theme segmented control
        let themePicker = app.segmentedControls["themePicker"]
        XCTAssertTrue(themePicker.waitForExistence(timeout: 5))
        themePicker.buttons["Dark"].tap()
        XCTAssertTrue(themePicker.buttons["Dark"].isSelected)
        attachScreenshot("settings-03-settings-en-dark")
        themePicker.buttons["Light"].tap()
        XCTAssertTrue(themePicker.buttons["Light"].isSelected)

        // 2. Default Braille code
        app.buttons["defaultBrailleCodeRow"].tap()
        XCTAssertTrue(app.navigationBars["Default Braille code"].waitForExistence(timeout: 5))
        app.buttons["brailleCodeOption_englishUncontracted"].tap()
        attachScreenshot("settings-04-braille-code-picker")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        // 3. Default page type
        app.buttons["defaultPageTypeRow"].tap()
        app.buttons["Double-sided"].tap()

        // Navigate back to Home and verify default page type & default Braille code apply first
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))
        let pageTypePicker = app.buttons["pageTypePicker"]
        XCTAssertTrue(pageTypePicker.waitForExistence(timeout: 5))
        let pageTypeDescription = "\(pageTypePicker.label) \(pageTypePicker.value as? String ?? "")"
        XCTAssertTrue(pageTypeDescription.contains("Double-sided"), pageTypeDescription)

        app.buttons["openTestPage"].tap()
        app.buttons["Translate page"].tap()
        let translation = app.staticTexts["translatedOutput"]
        assertText(translation, is: "a b\nc")

        // Override Braille code on this result, then verify next recognition resets to default
        app.buttons["brailleCode"].tap()
        app.buttons["Russian"].tap()
        assertText(translation, is: "а б\nц")
        app.buttons["Scan another page"].tap()
        app.buttons["openTestPage"].tap()
        app.buttons["Translate page"].tap()
        assertText(translation, is: "a b\nc")
        app.buttons["Scan another page"].tap()

        // 4. Live interface language switching (Chinese Simplified, Russian, German, System)
        app.buttons["settingsButton"].tap()
        app.buttons["interfaceLanguageRow"].tap()
        XCTAssertTrue(app.navigationBars["Interface language"].waitForExistence(timeout: 5))
        attachScreenshot("settings-05-language-picker-en")

        app.buttons["languageOption_zh-Hans"].tap()
        XCTAssertTrue(app.navigationBars["界面语言"].waitForExistence(timeout: 5))
        attachScreenshot("settings-06-language-picker-zh")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        attachScreenshot("settings-07-settings-zh")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Debrailler"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["翻译盲文"].waitForExistence(timeout: 5))
        attachScreenshot("settings-08-home-zh")

        // Relaunch and verify persisted Chinese localization + logo preserved
        app.terminate()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reader"] + segmentedPickerSize
        app.launch()
        XCTAssertTrue(app.staticTexts["Debrailler"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["翻译盲文"].waitForExistence(timeout: 5))

        // Switch to Russian, then German, then back to System
        app.buttons["settingsButton"].tap()
        app.buttons["interfaceLanguageRow"].tap()
        app.buttons["languageOption_ru"].tap()
        XCTAssertTrue(app.navigationBars["Язык интерфейса"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Настройки"].waitForExistence(timeout: 5))
        attachScreenshot("settings-09-settings-ru")
        app.buttons["interfaceLanguageRow"].tap()
        app.buttons["languageOption_de"].tap()
        XCTAssertTrue(app.navigationBars["Sprache"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        attachScreenshot("settings-10-settings-de")
        app.buttons["interfaceLanguageRow"].tap()
        app.buttons["languageOption_system"].tap()
        XCTAssertTrue(app.navigationBars["Interface language"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCornerEditsCanBeSavedCancelledAndReset() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings", "--ui-test-reader"]
        app.launch()
        app.buttons["Open test page"].tap()
        let adjust = app.buttons["Adjust corners"]
        adjust.tap()
        let corner = app.descendants(matching: .any)["pageCorner0"]
        XCTAssertTrue(corner.waitForExistence(timeout: 5))
        let original = corner.value as? String
        XCTAssertNotNil(original)

        func moveCorner() {
            let start = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: 32, dy: 42)))
        }
        moveCorner()
        let edited = corner.value as? String
        XCTAssertNotEqual(edited, original)
        attachScreenshot("corner-editor")
        app.buttons["Done"].tap()
        adjust.tap()
        XCTAssertEqual(corner.value as? String, edited)
        moveCorner()
        app.buttons["Cancel"].tap()
        adjust.tap()
        XCTAssertEqual(corner.value as? String, edited)
        app.buttons["Reset corners"].tap()
        XCTAssertEqual(corner.value as? String, original)
        app.buttons["Done"].tap()
        adjust.tap()
        XCTAssertEqual(corner.value as? String, original)
        app.buttons["Cancel"].tap()
        app.buttons["Translate page"].tap()
        XCTAssertTrue(app.staticTexts["translatedOutput"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testCancelRecognitionReturnsToSamePhoto() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings", "--ui-test-reader", "--ui-test-hold-recognition"]
        app.launch()
        app.buttons["Open test page"].tap()
        app.buttons["Translate page"].tap()
        app.buttons["Cancel translation"].tap()
        XCTAssertTrue(app.buttons["Inspect full-size page"].waitForExistence(timeout: 5))
        app.buttons["Retake or import another page"].tap()
        XCTAssertTrue(app.buttons["Import from Photos"].exists)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testScanSubjectMenuAtAccessibilityTextSize() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        app.launch()
        let menu = app.buttons["scanSubjectPicker"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Sign / Packaging"].tap()
        XCTAssertEqual(menu.value as? String, "Sign / Packaging")
        XCTAssertFalse(app.buttons["pageTypePicker"].exists)
        menu.tap()
        app.buttons["Document / Book Page"].tap()
        XCTAssertTrue(app.buttons["pageTypePicker"].exists)
    }

    @MainActor
    func testSignCaptureReviewAndResult() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings",
                               "--ui-test-reader", "--ui-test-capture"] + segmentedPickerSize
        app.launch()
        let subjectPicker = app.segmentedControls["scanSubjectPicker"]
        XCTAssertTrue(subjectPicker.waitForExistence(timeout: 5))
        // XCTest can report a 50-point control as 49.99999999999994 at fractional origins.
        XCTAssertGreaterThanOrEqual(subjectPicker.frame.height, 50 - 0.001)
        app.buttons["Sign / Packaging"].tap()
        XCTAssertFalse(app.buttons["pageTypePicker"].exists)
        attachScreenshot("sign-home")
        app.buttons["Scan with camera"].tap()
        XCTAssertTrue(app.navigationBars["Capture a sign"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Light from the top"].exists)
        let shutter = app.buttons["Take photo"]
        XCTAssertTrue(shutter.isEnabled)
        attachScreenshot("sign-capture")
        shutter.tap()
        XCTAssertTrue(app.buttons["Translate sign"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Adjust corners"].exists)
        XCTAssertFalse(app.buttons["pageTypePicker"].exists)
        attachScreenshot("sign-review")
        app.buttons["Inspect full-size photo"].tap()
        XCTAssertTrue(app.navigationBars["Inspect photo"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["Translate sign"].tap()
        assertText(app.staticTexts["translatedOutput"], is: "а б\nц")
        app.buttons["brailleCode"].tap()
        app.buttons["French"].tap()
        app.buttons["Uncontracted"].tap()
        assertText(app.staticTexts["translatedOutput"], is: "a b\nc")
        attachScreenshot("sign-result")
        app.buttons["Scan another sign"].tap()
        XCTAssertTrue(app.buttons["Sign / Packaging"].isSelected)
        app.terminate()
        app.launchArguments = ["--ui-test-skip-onboarding"] + segmentedPickerSize
        app.launch()
        XCTAssertTrue(app.buttons["Sign / Packaging"].isSelected)
        app.buttons["Document / Book Page"].tap()
        XCTAssertTrue(app.buttons["pageTypePicker"].exists)
    }

    @MainActor
    func testRussianCodePickerAndDetectedLanguageAction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reader",
                               "-lastScanSubject", "document", "-appLanguage", "ru", "-defaultBrailleTable", "russian"]
        app.launchEnvironment["DEBRAILLER_UI_TEST_TRANSCRIPT"] = "⠕⠾ ⠑⠎⠞ ⠇⠁ ⠎⠕⠗⠞⠊⠑ ⠙⠑ ⠎⠑⠉⠕⠥⠗⠎ ⠷ ⠛⠁⠥⠉⠓⠑"
        app.launch()
        app.buttons["openTestPage"].tap()
        app.buttons["Перевести страницу"].tap()
        let suggestion = app.buttons["suggestedBrailleCode"]
        let code = app.buttons["brailleCode"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        let shortCodeHeight = code.frame.height
        XCTAssertLessThanOrEqual(suggestion.frame.height, shortCodeHeight + 1)
        XCTAssertEqual(suggestion.frame.midX, code.frame.midX, accuracy: 1)
        attachScreenshot("ru-detected-language")
        suggestion.tap()
        XCTAssertEqual(code.value as? String, "Французский (без сокращений)")
        code.tap()
        XCTAssertTrue(app.buttons["Французский"].exists)
        attachScreenshot("ru-language-names")
        app.buttons["Китайский"].tap()
        let fallback = app.buttons["Двухклеточный упрощённый (пиньинь без словаря)"]
        XCTAssertTrue(fallback.waitForExistence(timeout: 5))
        fallback.tap()
        XCTAssertEqual(code.value as? String, "Двухклеточный упрощённый китайский (пиньинь без словаря)")
        XCTAssertLessThanOrEqual(code.frame.height, shortCodeHeight + 1)
        attachScreenshot("ru-long-code")
    }

    @MainActor
    func testSignSuggestionNeedsATapAndEmptyReadGivesFramingAdvice() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings", "--ui-test-reader"] + segmentedPickerSize
        app.launchEnvironment["DEBRAILLER_UI_TEST_TRANSCRIPT"] = "⠕⠾ ⠑⠎⠞ ⠇⠁ ⠎⠕⠗⠞⠊⠑ ⠙⠑ ⠎⠑⠉⠕⠥⠗⠎ ⠷ ⠛⠁⠥⠉⠓⠑"
        app.launch()
        app.buttons["Sign / Packaging"].tap()
        app.buttons["openTestPage"].tap()
        app.buttons["Translate sign"].tap()
        let suggestion = app.buttons["suggestedBrailleCode"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        let code = app.buttons["brailleCode"]
        XCTAssertEqual(code.value as? String, "Russian")
        suggestion.tap()
        XCTAssertEqual(code.value as? String, "French (uncontracted)")
        app.buttons["Scan another sign"].tap()
        app.buttons["openTestPage"].tap()
        app.buttons["Translate sign"].tap()
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        XCTAssertEqual(code.value as? String, "Russian")

        app.terminate()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reader"] + segmentedPickerSize
        app.launchEnvironment["DEBRAILLER_UI_TEST_TRANSCRIPT"] = "⠀"
        app.launch()
        app.buttons["openTestPage"].tap()
        app.buttons["Translate sign"].tap()
        XCTAssertTrue(app.staticTexts["Move closer and face the sign straight on, with your phone parallel to the dots."].waitForExistence(timeout: 10))
        XCTAssertFalse(suggestion.exists)
    }

    @MainActor
    func testRecognitionFailureExposesErrorAndKeepsSamePhotoRetry() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let fixtures = [
            ("Document / Book Page", "Translate page", "Couldn’t read this page", "Review page"),
            ("Sign / Packaging", "Translate sign", "Couldn’t read this sign", "Review sign")
        ]
        for (subject, translate, title, reviewTitle) in fixtures {
            app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings",
                                   "--ui-test-reader", "--ui-test-fail-recognition", "-appLanguage", "en"] + segmentedPickerSize
            app.launch()
            app.buttons[subject].tap()
            app.buttons["openTestPage"].tap()
            XCTAssertTrue(app.navigationBars[reviewTitle].waitForExistence(timeout: 5))
            app.buttons[translate].tap()
            let failure = app.descendants(matching: .any)["recognitionFailure"].firstMatch
            XCTAssertTrue(failure.waitForExistence(timeout: 10))
            XCTAssertEqual(failure.label, "\(title). Synthetic OCR failure.")
            XCTAssertTrue(app.navigationBars[title].exists)
            XCTAssertFalse(app.navigationBars[reviewTitle].exists)
            XCTAssertTrue(app.buttons[translate].exists)
            XCTAssertFalse(app.staticTexts["translatedOutput"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testUnavailableCameraReturnsToScanner() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings"]
        app.launch()
        app.buttons["Scan with camera"].tap()
        XCTAssertTrue(app.staticTexts["Camera unavailable"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Import from Photos"].waitForExistence(timeout: 5))
    }

    #if DEBUG
    // The remote Photos picker exposes the grid in its snapshot but can hide
    // individual thumbnails from queries. Its privacy notice grows with Dynamic Type.
    private static func firstThumbnail(in snapshot: String) -> CGRect? {
        guard snapshot.contains("PXGGridLayout-Info") else { return nil }
        for line in snapshot.split(separator: "\n") where line.contains("Image,") {
            guard let start = line.range(of: "{{"), let end = line.range(of: "}}"),
                  start.lowerBound < end.upperBound else { continue }
            let frame = NSCoder.cgRect(for: String(line[start.lowerBound..<end.upperBound]))
            // The seeded photo is the first square in the leftmost column.
            if frame.minX == 0, frame.minY > 0, frame.width > 0, abs(frame.width - frame.height) < 1 {
                return frame
            }
        }
        return nil
    }

    // Opt in on a simulator seeded with the chosen example as the newest photo.
    // This path uses Photos and the bundled models without any reader or camera overrides.
    @MainActor
    func testStoreExample() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let subject = environment["DEBRAILLER_STORE_EXAMPLE"], ["page", "sign"].contains(subject),
              let expected = environment["DEBRAILLER_STORE_TEXT"], !expected.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_DEBRAILLER_STORE_EXAMPLE and TEST_RUNNER_DEBRAILLER_STORE_TEXT.")
        }
        continueAfterFailure = false
        let sign = subject == "sign"
        let app = XCUIApplication()
        app.launchArguments = ["-hasSeenScanGuide", "YES", "-appLanguage", "en", "-appTheme", "light",
                               "-lastScanSubject", sign ? "sign" : "document",
                               "-defaultPageSide", "single", "-defaultBrailleTable", "englishUncontracted"]
        app.launch()
        let picker = app.buttons["Import from Photos"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons[sign ? "Sign / Packaging" : "Document / Book Page"].isSelected)
        attachScreenshot("store-\(subject)-home")
        picker.tap()
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            Self.firstThumbnail(in: app.debugDescription) != nil
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 30), .completed)
        let frame = try XCTUnwrap(Self.firstThumbnail(in: app.debugDescription))
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        let action = app.buttons[sign ? "Translate sign" : "Translate page"]
        XCTAssertTrue(action.waitForExistence(timeout: 20))
        if !sign {
            let detected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"),
                                                     object: app.buttons["Adjust corners"])
            XCTAssertEqual(XCTWaiter.wait(for: [detected], timeout: 25), .completed)
        }
        attachScreenshot("store-\(subject)-review")
        action.tap()
        let translation = app.staticTexts["translatedOutput"]
        XCTAssertTrue(translation.waitForExistence(timeout: 120))
        XCTAssertEqual(translation.label, expected.replacingOccurrences(of: "|", with: "\n"))
        if sign {
            app.buttons["Raw Braille"].tap()
            XCTAssertTrue(app.staticTexts["rawOutput"].waitForExistence(timeout: 5))
        }
        attachScreenshot("store-\(subject)-result")
        if !sign {
            app.buttons["Review this photo again"].tap()
            app.buttons["Adjust corners"].tap()
            XCTAssertTrue(app.navigationBars["Adjust corners"].waitForExistence(timeout: 5))
            attachScreenshot("store-page-corners")
        }
    }

    @MainActor
    func testProductionScreenshotWalkthrough() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEBRAILLER_UI_SCREENSHOTS"] == "1" ||
                environment["TEST_RUNNER_DEBRAILLER_UI_SCREENSHOTS"] == "1" else {
            throw XCTSkip("Seed a Braille page using simctl addmedia and set TEST_RUNNER_DEBRAILLER_UI_SCREENSHOTS=1.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-reset-onboarding", "--ui-test-reset-settings"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Set up the page"].waitForExistence(timeout: 5))
        advanceGuide(in: app)
        app.buttons["Start scanning"].tap()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))
        attachScreenshot("04-home")

        app.buttons["Scan with camera"].tap()
        XCTAssertTrue(app.staticTexts["Camera unavailable"].waitForExistence(timeout: 5))
        attachScreenshot("05-camera-unavailable")
        app.buttons["capturePhotoImport"].tap()
        let photosLoaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            Self.firstThumbnail(in: app.debugDescription) != nil
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [photosLoaded], timeout: 45), .completed,
                       "Seed the simulator with a Braille photo.")
        attachScreenshot("06-photos-picker")
        let frame = try XCTUnwrap(Self.firstThumbnail(in: app.debugDescription))
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        XCTAssertTrue(app.buttons["Inspect full-size page"].waitForExistence(timeout: 10))
        attachScreenshot("07-review")
        let adjust = app.buttons["Adjust corners"]
        let detected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: adjust)
        XCTAssertEqual(XCTWaiter.wait(for: [detected], timeout: 15), .completed)
        adjust.tap()
        XCTAssertTrue(app.navigationBars["Adjust corners"].waitForExistence(timeout: 5))
        let corner = app.descendants(matching: .any)["pageCorner0"]
        let original = corner.value as? String
        let start = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: 6, dy: 5)))
        XCTAssertNotEqual(corner.value as? String, original)
        attachScreenshot("07-corner-editor")
        app.buttons["Done"].tap()

        app.buttons["Translate page"].tap()
        let output = app.staticTexts["translatedOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 60))
        let code = app.buttons["brailleCode"]
        code.tap()
        app.buttons["Russian"].tap()
        XCTAssertTrue(output.waitForExistence(timeout: 5))
        XCTAssertTrue(output.label.contains("рваные сапожки"), output.label)
        attachScreenshot("08-translation")

        app.terminate()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-capture"]
        app.launch()
        app.buttons["Scan with camera"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["captureGuidance"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["captureGuidance"].label.contains("Light from the top"))
        XCTAssertTrue(app.buttons["Take photo"].isEnabled)
        attachScreenshot("09-capture-guidance")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments.append("--ui-test-capture-ready")
        app.launch()
        app.buttons["Scan with camera"].tap()
        let shutter = app.buttons["Take photo"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        XCTAssertTrue(shutter.isEnabled)
        shutter.tap()
        XCTAssertTrue(app.buttons["Inspect full-size page"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))
    }
    #endif
    #endif

    @MainActor
    func testProductionLaunchCanCancelSystemPhotoPicker() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-skip-onboarding", "--ui-test-reset-settings"]
        app.launch()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Import from Photos"].exists)
        XCTAssertFalse(app.buttons["Open test page"].exists)
        try app.performAccessibilityAudit(for: .sufficientElementDescription)
        app.buttons["Import from Photos"].tap()
        let dismiss = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close"])).firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout: 10))
        dismiss.tap()
        XCTAssertTrue(app.buttons["Scan with camera"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func advanceGuide(in app: XCUIApplication) {
        attachScreenshot("01-guide-setup")
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Frame all four corners"].waitForExistence(timeout: 5))
        attachScreenshot("02-guide-framing")
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Scan a sign or package"].waitForExistence(timeout: 5))
        attachScreenshot("02b-guide-sign")
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Check your translation"].waitForExistence(timeout: 5))
        attachScreenshot("03-guide-translation")
    }

    @MainActor
    private func assertText(_ element: XCUIElement, is expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), file: file, line: line)
        let labelMatches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [labelMatches], timeout: 5), .completed, file: file, line: line)
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
