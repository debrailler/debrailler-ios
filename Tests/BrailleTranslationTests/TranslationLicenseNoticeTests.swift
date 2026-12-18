import BrailleTranslation
import XCTest

final class TranslationLicenseNoticeTests: XCTestCase {
    func testNoticesShipOffline() throws {
        let lgpl = try XCTUnwrap(TranslationLicenseNotice.liblouis.licenseText)
        let credits = try XCTUnwrap(TranslationLicenseNotice.liblouis.copyrightNotices)
        let mit = try XCTUnwrap(TranslationLicenseNotice.jieba.licenseText)
        XCTAssertTrue(lgpl.contains("GNU LESSER GENERAL PUBLIC LICENSE"))
        XCTAssertTrue(credits.contains("copyright (C) 1999-2006 by The BRLTTY Team"))
        XCTAssertTrue(credits.contains("Copyright (C) 2016 Davy Kager, Dedicon"))
        XCTAssertTrue(credits.contains("Copyright (C) 2018 SBS Schweizerische Bibliothek"))
        XCTAssertTrue(credits.contains("German Grade 1 tables for back-translation only"))
        XCTAssertTrue(mit.contains("Copyright (c) 2013 Sun Junyi"))
        XCTAssertTrue(mit.contains("THE SOFTWARE IS PROVIDED"))
        XCTAssertEqual(TranslationLicenseNotice.bundled.contains(.jieba), BrailleTranslator.hasHanziLexicon)
    }
}
