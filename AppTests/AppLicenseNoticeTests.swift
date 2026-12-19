import XCTest
@testable import Debrailler

final class AppLicenseNoticeTests: XCTestCase {
    func testNoticesInHostBundle() throws {
        let opencv = try XCTUnwrap(AppLicenseNotice.opencv.licenseText())
        for marker in ["KleidiCV 26.03", "zlib 1.3.2", "SoftFloat", "1993 by Sun Microsystems",
                       "2004 by Sun Microsystems", "MD-Mathematische Dienste GmbH", "Apache License"] {
            XCTAssertTrue(opencv.contains(marker), marker)
        }
        XCTAssertEqual(opencv.components(separatedBy: "provided that this notice\nis preserved.").count, 3)
        XCTAssertTrue(opencv.contains("END OF TERMS AND CONDITIONS"))

        let models = try XCTUnwrap(AppLicenseNotice.models.licenseText())
        for marker in ["OpenMMLab RTMDet-s", "MobileNetV4-Conv-Medium", "Apache License", "END OF TERMS AND CONDITIONS"] {
            XCTAssertTrue(models.contains(marker), marker)
        }

        let rust = try XCTUnwrap(AppLicenseNotice.rust.licenseText())
        XCTAssertTrue(rust.contains("addr2line 0.25.1\nCopyright (c) 2016-2018 The gimli Developers"))
        XCTAssertFalse(rust.contains("available under OpenCV"))
        for marker in ["zmij 1.0.23", "Permission is hereby granted", "THE SOFTWARE IS PROVIDED",
                       "serde_json", "gimli", "rustc-demangle", "UNICODE LICENSE V3"] {
            XCTAssertTrue(rust.contains(marker), marker)
        }

        let app = try XCTUnwrap(AppLicenseNotice.debrailler.licenseText())
        XCTAssertTrue(app.contains("Debrailler · MIT"))
        XCTAssertTrue(app.contains("MIT License"))
        XCTAssertTrue(app.contains("Permission is hereby granted, free of charge"))
    }
}
