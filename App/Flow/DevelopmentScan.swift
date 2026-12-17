#if DEBUG && targetEnvironment(simulator)
import CoreGraphics
import Foundation
import PageRectification

/// Explicit simulator UI-test injection. Device and release builds exclude this reader.
struct DevelopmentScan: BrailleRecognizer {
    static var enabled: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-test-reader")
    }

    private struct FixtureFailure: LocalizedError {
        var errorDescription: String? { "Synthetic OCR failure." }
    }

    static let transcription = "⠁ ⠃\n⠉"
    static func page() -> CGImage {
        let context = CGContext(data: nil, width: 120, height: 160, bitsPerComponent: 8,
                                bytesPerRow: 120, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.setFillColor(gray: 0.97, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 160))
        context.setFillColor(gray: 0.2, alpha: 1)
        for (x, y) in [(16, 132), (60, 132), (60, 127), (16, 108), (21, 108)] {
            context.fillEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
        }
        return context.makeImage()!
    }

    func detectCorners(in image: CGImage) async -> PageCorners? {
        PageRectifier().detectCorners(in: image)
    }

    func recognize(image: CGImage, mode: PageSideMode, selection: PageCornerSelection,
                   orientation: PageOrientation,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> BrailleResult {
        if ProcessInfo.processInfo.arguments.contains("--ui-test-hold-recognition") {
            try await Task.sleep(for: .seconds(60))
        }
        for step in 1...10 {
            try await Task.sleep(for: .milliseconds(200))
            progress(Double(step) / 10)
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-fail-recognition") {
            throw FixtureFailure()
        }
        let text = ProcessInfo.processInfo.environment["DEBRAILLER_UI_TEST_TRANSCRIPT"] ?? Self.transcription
        return BrailleResult(text: text, width: image.width, height: image.height)
    }
}
#endif
