import AVFoundation
import XCTest
@testable import Debrailler

final class CaptureGuidanceTests: XCTestCase {
    private let square = CaptureQuad([
        CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.1),
        CGPoint(x: 0.9, y: 0.9), CGPoint(x: 0.1, y: 0.9)
    ])!

    func testFrameMarginRequiresAllFourCorners() {
        XCTAssertTrue(square.hasMargin)
        var clipped = square.corners
        clipped[2].x = 0.971
        XCTAssertFalse(CaptureQuad(clipped)!.hasMargin)
    }

    func testFaceOnSheetCanRotateWithinANonsquarePreview() throws {
        let preview = CGSize(width: 400, height: 800)
        let angle = CGFloat.pi / 4
        let corners = CGRect(x: -75, y: -120, width: 150, height: 240)
        let points = [
            CGPoint(x: corners.minX, y: corners.minY), CGPoint(x: corners.maxX, y: corners.minY),
            CGPoint(x: corners.maxX, y: corners.maxY), CGPoint(x: corners.minX, y: corners.maxY)
        ].map { p in
            CGPoint(x: 0.5 + (p.x * cos(angle) - p.y * sin(angle)) / preview.width,
                    y: 0.5 + (p.x * sin(angle) + p.y * cos(angle)) / preview.height)
        }
        XCTAssertTrue(try XCTUnwrap(CaptureQuad(points)).isAligned(in: preview))
    }

    func testAlignmentToleratesMildPerspectiveAndRejectsSevereOrInvalidQuads() throws {
        let preview = CGSize(width: 600, height: 800)
        func aligned(_ points: [(CGFloat, CGFloat)]) throws -> Bool {
            try XCTUnwrap(CaptureQuad(points.map { CGPoint(x: $0.0, y: $0.1) })).isAligned(in: preview)
        }
        XCTAssertTrue(try aligned([(0.15, 0.12), (0.85, 0.10), (0.91, 0.91), (0.10, 0.90)]))
        XCTAssertFalse(try aligned([(0.30, 0.10), (0.70, 0.10), (0.90, 0.90), (0.10, 0.90)]))
        XCTAssertFalse(try aligned([(0.10, 0.30), (0.90, 0.10), (0.90, 0.90), (0.10, 0.70)]))
        XCTAssertFalse(try aligned([(0.10, 0.10), (0.75, 0.10), (0.90, 0.30), (0.25, 0.30)]))
        XCTAssertFalse(try aligned([(0.10, 0.10), (0.90, 0.90), (0.90, 0.10), (0.10, 0.90)]))
        XCTAssertFalse(try aligned(Array(repeating: (0.5, 0.5), count: 4)))
    }

    func testCaptureRequiresThreeConsecutiveAlignedQuadsAndDropsOnLoss() {
        var stability = AlignmentStability()
        var checks = CaptureChecks(framed: true, sharp: true, lighting: .top)
        for (aligned, ready) in [(true, false), (true, false), (true, true), (false, false),
                                 (true, false), (true, false), (true, true)] {
            checks.aligned = stability.update(aligned: aligned)
            XCTAssertEqual(checks.ready, ready)
        }
    }

    func testSignCoachingIsIndependentOfPageChecks() throws {
        let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        let image = try XCTUnwrap(context?.makeImage())
        for sharp in [false, true] {
            let frame = CameraDisplay(preview: image, quad: nil, checks: CaptureChecks(sharp: sharp, lighting: .bottom))
            XCTAssertEqual(CaptureCue(frame, subject: .sign), sharp ? .signReady : .signFocus)
            XCTAssertEqual(CaptureCue(frame, subject: .document), .frame)
            XCTAssertFalse(frame.checks.ready)
        }
    }

    func testSignFocusMeasuresDetailOnlyAtTheCenter() {
        let width = 64, height = 48, stride = 72
        var pixels = [UInt8](repeating: 140, count: height * stride)
        func variance() -> Double {
            pixels.withUnsafeBufferPointer {
                signFocusVariance(luma: $0.baseAddress!, width: width, height: height, stride: stride)
            }
        }
        XCTAssertEqual(variance(), 0)
        for y in 0..<height {
            pixels[y * stride + 2] = 40
        }
        XCTAssertEqual(variance(), 0)
        for y in 20..<28 {
            pixels[y * stride + 30] = 40
        }
        XCTAssertGreaterThan(variance(), FocusStability.minimumVariance)
    }

    func testFocusNeedsThreeStableSharpMeasurementsAfterAutofocusSettles() {
        var focus = FocusStability()
        XCTAssertFalse(focus.update(variance: 5, focusing: false))
        XCTAssertFalse(focus.update(variance: 40, focusing: false))
        XCTAssertFalse(focus.update(variance: 41, focusing: false))
        XCTAssertFalse(focus.update(variance: 40, focusing: true))
        XCTAssertFalse(focus.update(variance: 40, focusing: false))
        XCTAssertFalse(focus.update(variance: 75, focusing: false))
        XCTAssertTrue(focus.update(variance: 74, focusing: false))
        XCTAssertTrue(focus.update(variance: 76, focusing: false))
    }

    func testDotShadowDirectionAndPageInterior() {
        let width = 240, height = 320, stride = width + 16
        func detail(dy: Int, dx: Int = 0, outside: Bool = false) -> PageDetail {
            var pixels = [UInt8](repeating: 170, count: stride * height)
            let xs = outside ? 2 ..< 22 : 40 ..< 200
            for y in Swift.stride(from: 40, to: 280, by: 12) {
                for x in Swift.stride(from: xs.lowerBound, to: xs.upperBound, by: 12) {
                    pixels[y * stride + x] = 210
                    pixels[(y + dy) * stride + x + dx] = 115
                }
            }
            return pixels.withUnsafeBufferPointer {
                PageDetail.measure(luma: $0.baseAddress!, width: width, height: height, stride: stride, quad: square)
            }
        }
        XCTAssertEqual(detail(dy: 2).lighting, .top)
        XCTAssertEqual(detail(dy: -2).lighting, .bottom)
        XCTAssertEqual(detail(dy: 0, dx: 2).lighting, .diffuse)
        let background = detail(dy: 2, outside: true)
        XCTAssertEqual(background.lighting, .unclear)
        XCTAssertEqual(background.sharpness, 0)

        var checks = CaptureChecks(framed: true, aligned: true, sharp: true, lighting: .bottom, requiresTopLight: true)
        XCTAssertFalse(checks.ready)
        checks.requiresTopLight = false
        XCTAssertTrue(checks.ready)
        checks.requiresTopLight = true
        checks.lighting = .diffuse
        XCTAssertTrue(checks.ready)
        checks.lighting = .unclear
        XCTAssertFalse(checks.ready)
    }

    func testWindowCanDeliverAsSoonAsFocusSettlesAndPicksTheSharpestOriginal() {
        var window = BestFrameWindow<Int>()
        XCTAssertNil(window.observe(time: 0, score: 60, eligible: true, ready: false) { 1 })
        XCTAssertNil(window.observe(time: 0.1, score: 80, eligible: true, ready: false) { 2 })
        XCTAssertEqual(window.observe(time: 0.2, score: 70, eligible: true, ready: true) { 3 }, 2)
    }

    func testWindowExpiresOldFramesAndResetsOnInvalidInputOrSessionGap() {
        var window = BestFrameWindow<Int>()
        for i in 0..<11 {
            XCTAssertNil(window.observe(time: Double(i) / 10, score: i == 0 ? 100 : Double(i),
                                        eligible: true, ready: false) { i })
        }
        XCTAssertEqual(window.observe(time: 1.1, score: 8, eligible: true, ready: true) { 11 }, 10)
        XCTAssertNil(window.observe(time: 2, score: 100, eligible: true, ready: false) { 20 })
        XCTAssertNil(window.observe(time: 2.1, score: 10, eligible: false, ready: false) {
            XCTFail("Copied an ineligible frame"); return 21
        })
        XCTAssertEqual(window.observe(time: 2.2, score: 20, eligible: true, ready: true) { 22 }, 22)
        XCTAssertNil(window.observe(time: 3, score: 99, eligible: true, ready: false) { 30 })
        XCTAssertEqual(window.observe(time: 4, score: 20, eligible: true, ready: true) { 40 }, 40)
    }

    func testAllStillRequestsDisableFlashAndTorchPolicyIsOff() {
        XCTAssertEqual(CameraLightPolicy.torch, .off)
        let prepared = CameraLightPolicy.photoSettings()
        let requested = CameraLightPolicy.photoSettings()
        XCTAssertTrue([prepared, requested].allSatisfy { $0.flashMode == .off })
        XCTAssertNotEqual(prepared.uniqueID, requested.uniqueID)
    }

    func testRectangleFallbackNeedsSeveralImageSupportedEdges() {
        let width = 250, height = 350
        var pixels = [UInt8](repeating: 90, count: width * height)
        func supported() -> Bool {
            pixels.withUnsafeBufferPointer {
                square.hasPaperEdges(luma: $0.baseAddress!, width: width, height: height, stride: width)
            }
        }
        XCTAssertFalse(supported())
        for y in 35..<315 {
            for x in 25..<225 { pixels[y * width + x] = 190 }
        }
        XCTAssertTrue(supported())
        for y in 35..<315 {
            for x in 25..<225 { pixels[y * width + x] = 90 }
            for x in 25..<50 { pixels[y * width + x] = 190 }
        }
        XCTAssertFalse(supported())
    }
}
