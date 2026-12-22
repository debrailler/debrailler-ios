import XCTest
@testable import Debrailler

final class AppLicenseNoticeTests: XCTestCase {
    func testOpenCVPreservesDistinctLegacyNotices() throws {
        let text = try XCTUnwrap(AppLicenseNotice.opencv.licenseText())
        for (marker, expected) in [
            ("Intel License Agreement", 1),
            ("Copyright (C) 2014, Itseez, Inc, all rights reserved.", 1),
            ("* The name of Intel Corporation may not be used to endorse or promote products", 1),
            ("* The name of the copyright holders may not be used to endorse or promote products", 1),
            ("* Neither the names of the copyright holders nor the names of the contributors", 1),
            // The two older agreements share these lines but differ on endorsement.
            ("Copyright (C) 2000, Intel Corporation, all rights reserved.", 2),
            ("* Redistribution's in binary form must reproduce the above copyright notice,", 2),
            ("In no event shall the Intel Corporation or contributors be liable for any direct,", 2),
        ] {
            XCTAssertEqual(text.components(separatedBy: marker).count - 1, expected, marker)
        }
    }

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

        let archive = try XCTUnwrap(Bundle.main.url(forResource: "Rust-Licenses", withExtension: "zip"))
        XCTAssertTrue(try Data(contentsOf: archive).starts(with: [0x50, 0x4b, 0x03, 0x04]))
        let rust = try XCTUnwrap(AppLicenseNotice.rust.licenseText())
        XCTAssertTrue(rust.contains("Copyright (c) 2016-2018 The gimli Developers"))
        XCTAssertFalse(rust.contains("available under OpenCV"))
        for marker in ["addr2line", "zmij", "Permission is hereby granted", "THE SOFTWARE IS PROVIDED",
                       "serde_json", "gimli", "rustc-demangle", "UNICODE LICENSE V3"] {
            XCTAssertTrue(rust.contains(marker), marker)
        }

        let app = try XCTUnwrap(AppLicenseNotice.debrailler.licenseText())
        XCTAssertTrue(app.contains("Debrailler · MIT"))
        XCTAssertTrue(app.contains("MIT License"))
        XCTAssertTrue(app.contains("Permission is hereby granted, free of charge"))
    }
}
