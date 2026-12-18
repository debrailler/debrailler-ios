import CoreGraphics
import XCTest
@testable import Debrailler

final class SignsModelTests: XCTestCase {
    private func models() throws -> URL {
        let directory = try XCTUnwrap(Bundle.main.resourceURL).appending(path: "Models")
        for model in ["NaturalStage1", "NaturalStage2Factorized", "NaturalStage2Hybrid"] {
            guard FileManager.default.fileExists(atPath: directory.appending(path: model + ".mlmodelc").path) else {
                throw XCTSkip("Stage the three Signs models to run the reader checks.")
            }
        }
        return directory
    }

    /// A positive strip forces both cell readers to load after the region detector.
    /// The current model packages omit the historical license metadata field.
    func testReadSyntheticSignWithBundledModels() async throws {
        _ = try models()
        let context = try XCTUnwrap(CGContext(data: nil, width: 640, height: 240, bitsPerComponent: 8,
                                              bytesPerRow: 640, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.4, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 240))
        let expected = "⠓⠑⠇⠇⠕ ⠺⠕⠗⠇⠙"
        for (column, cell) in expected.unicodeScalars.enumerated() where cell != " " {
            let mask = Int(cell.value - 0x2800)
            for dot in 0..<6 where mask & (1 << dot) != 0 {
                let rect = CGRect(x: 68 + column * 47 + (dot / 3) * 19, y: 133 - (dot % 3) * 19,
                                  width: 12, height: 12)
                context.setFillColor(gray: 0.1, alpha: 1)
                context.fillEllipse(in: rect.offsetBy(dx: 2, dy: -2))
                context.setFillColor(gray: 0.9, alpha: 1)
                context.fillEllipse(in: rect)
            }
        }
        let sign = try XCTUnwrap(context.makeImage())
        let reader = CoreMLNaturalSceneRecognizer()
        let result = try await reader.recognize(image: sign, mode: .unknown) { _ in }
        XCTAssertEqual(result.text, expected)
    }

    func testCellModelIsRejectedInPlaceOfRegionDetector() async throws {
        let directory = try models()
        let files = FileManager.default
        let temporary = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: temporary) }
        try files.copyItem(at: directory.appending(path: "NaturalStage2Factorized.mlmodelc"),
                           to: temporary.appending(path: "NaturalStage1.mlmodelc"))
        let reader = CoreMLNaturalSceneRecognizer(modelDirectory: temporary)
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        let image = try XCTUnwrap(context?.makeImage())
        do {
            _ = try await reader.recognize(image: image, mode: .unknown) { _ in }
            XCTFail("The reader accepted a different model under the expected filename.")
        } catch RecognitionError.invalidModel { }
    }
}
