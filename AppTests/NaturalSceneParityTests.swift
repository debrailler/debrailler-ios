import CoreML
import Foundation
import XCTest

@testable import Debrailler

/// The same actor and image path as a photo import. Copy the fixture folder into Documents
/// on a device. A simulator can use the generated bundle directly from the checkout.
final class NaturalSceneParityTests: XCTestCase {
    private struct Index: Decodable {
        struct Fixture: Decodable { let id, kind, reference, python: String }
        let cases: [Fixture]
    }

    func testCoreMLPooledCEROnFrozenCleanFixtureImages() async throws {
        let installed = URL.documentsDirectory.appendingPathComponent("parity_fixtures")
        let supplied = ProcessInfo.processInfo.environment["DEBRAILLER_NATURAL_FIXTURES"]
            .map { URL(fileURLWithPath: $0) }
        let folder = supplied ?? installed
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("index.json").path) else {
            throw XCTSkip("Supply a separately approved parity fixture directory.")
        }
        let index = try JSONDecoder().decode(
            Index.self, from: Data(contentsOf: folder.appendingPathComponent("index.json")))
        XCTAssertTrue((12...16).contains(index.cases.count))
        let reader = CoreMLNaturalSceneRecognizer()
        var swiftErrors = 0
        var pythonErrors = 0
        var referenceLength = 0
        var negatives = 0
        var falsePositives = 0
        var rows: [String] = []
        for item in index.cases {
            let url = folder.appendingPathComponent(item.id).appendingPathComponent("image.png")
            let image = try InputAdapter.orientedImage(from: Data(contentsOf: url))
            let result = try await reader.recognize(image: image, mode: .unknown) { _ in }
            if item.kind.hasPrefix("negative") {
                negatives += 1
                if !result.text.isEmpty { falsePositives += 1 }
                XCTAssertTrue(result.text.isEmpty, "False positive on \(item.id)")
            } else if item.kind == "unlabeled-braille" {
                XCTAssertTrue(
                    result.text.unicodeScalars.contains { (0x2801...0x283F).contains($0.value) },
                    "Harlingen has visible Braille. Its historical label omits the inscription.")
            } else {
                referenceLength += item.reference.count
                swiftErrors += editDistance(result.text, item.reference)
                pythonErrors += editDistance(item.python, item.reference)
            }
            rows.append(
                "\(item.id) \(item.kind)\nReference  \(item.reference)\nPython  \(item.python)\nSwift  \(result.text)"
            )
        }
        XCTAssertEqual(negatives, 3)
        XCTAssertGreaterThan(referenceLength, 0)
        let delta = 100 * Double(abs(swiftErrors - pythonErrors)) / Double(max(1, referenceLength))
        let summary =
            "Swift \(swiftErrors)/\(referenceLength), Python \(pythonErrors)/\(referenceLength), absolute CER delta \(delta) pp, negative FPs \(falsePositives)/\(negatives)"
        let receipt = XCTAttachment(string: ([summary] + rows).joined(separator: "\n\n"))
        receipt.name = "Clean validation Core ML parity"
        receipt.lifetime = .keepAlways
        add(receipt)
        print(summary)
        XCTAssertLessThanOrEqual(delta, 0.25, summary)
    }

    private func editDistance(_ text: String, _ reference: String) -> Int {
        let target = Array(reference)
        var previous = Array(0...target.count)
        for (index, letter) in text.enumerated() {
            var row = [index + 1]
            for (j, other) in target.enumerated() {
                row.append(min(row[j] + 1, previous[j + 1] + 1, previous[j] + (letter == other ? 0 : 1)))
            }
            previous = row
        }
        return previous[target.count]
    }
}
