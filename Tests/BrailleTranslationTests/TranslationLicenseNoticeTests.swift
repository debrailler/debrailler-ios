import BrailleTranslation
import XCTest

final class TranslationLicenseNoticeTests: XCTestCase {
    func testNoticesShipOffline() throws {
        let lgpl = try XCTUnwrap(TranslationLicenseNotice.liblouis.licenseText)
        let credits = try XCTUnwrap(TranslationLicenseNotice.liblouis.copyrightNotices)
        let mit = try XCTUnwrap(TranslationLicenseNotice.jieba.licenseText)
        XCTAssertTrue(lgpl.contains("GNU LESSER GENERAL PUBLIC LICENSE"))
        XCTAssertTrue(credits.contains("The BRLTTY Team"))
        XCTAssertTrue(mit.contains("Copyright (c) 2013 Sun Junyi"))
        XCTAssertTrue(mit.contains("THE SOFTWARE IS PROVIDED"))
        XCTAssertEqual(TranslationLicenseNotice.bundled.contains(.jieba), BrailleTranslator.hasHanziLexicon)
    }
}
