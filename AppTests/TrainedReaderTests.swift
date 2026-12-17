import CoreGraphics
import Darwin
import Foundation
import XCTest
@testable import Debrailler

/// Opt-in check with a real, known-positive page installed in the test host's Documents directory.
final class TrainedReaderTests: XCTestCase {
    func testCoreMLReadsInstalledPage() async throws {
        let reader = CoreMLHybridRecognizer()
        let cold = try await read(reader, name: "Core ML")
        let warm = try await read(reader, name: "Core ML (warm)")
        XCTAssertTrue(cold == warm, "The same reader returned different transcripts.")
    }

    func testCancellationInNativeTileCallback() async throws {
        let reader = CoreMLHybridRecognizer()
        let image = try installedPage()
        // Cancel on the first progress report after the initial 10% setup,
        // then make sure the actor can still complete a new request.
        let cancelled = Task {
            try await reader.recognize(image: image, mode: .unknown) { fraction in
                if fraction > 0.1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            _ = try await cancelled.value
            XCTFail("Cancelled recognition returned a result")
        } catch is CancellationError {}
        let retry = try await reader.recognize(image: image, mode: .unknown) { _ in }
        XCTAssertFalse(retry.cells.isEmpty)
    }

    private func installedPage() throws -> CGImage {
        let url = URL.documentsDirectory.appending(path: "phase5-smoke.jpg")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Install a positive page as Documents/phase5-smoke.jpg for trained-reader verification.")
        }
        return try InputAdapter.orientedImage(from: Data(contentsOf: url))
    }

    private func read(_ reader: any BrailleRecognizer, name: String) async throws -> String {
        let image = try installedPage()
        let start = ContinuousClock.now
        let result = try await reader.recognize(image: image, mode: .unknown) { _ in }
        let elapsed = start.duration(to: .now)
        XCTAssertEqual(result.width, image.width)
        XCTAssertEqual(result.height, image.height)
        XCTAssertTrue(result.text.unicodeScalars.contains { (0x2801...0x28ff).contains($0.value) },
                      "\(name) returned no raised Braille cells on the positive test page.")
        var usage = rusage()
        let peak = getrusage(RUSAGE_SELF, &usage) == 0 ? String(usage.ru_maxrss) : "unavailable"
        // Darwin reports ru_maxrss in bytes. This is process-lifetime peak RSS.
        let metrics = "\(name), \(image.width)×\(image.height), \(result.cells.count) cells, \(elapsed), peak RSS \(peak) bytes"
        let receipt = XCTAttachment(string: metrics)
        receipt.name = "Trained reader smoke"
        receipt.lifetime = .keepAlways
        add(receipt)
        // A supplied reference opts this fixture into transcript comparison in the local test report.
        if FileManager.default.fileExists(atPath: URL.documentsDirectory.appending(path: "phase5-reference.txt").path) {
            let prediction = XCTAttachment(string: result.text)
            prediction.name = "Raw Braille — \(name)"
            prediction.lifetime = .keepAlways
            add(prediction)
        }
        print(metrics)
        return result.text
    }
}
