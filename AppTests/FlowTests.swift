import CoreGraphics
import XCTest
import PageRectification
@testable import Debrailler

final class FlowTests: XCTestCase {
    /// Holds a native-style job past cancellation and lets the test release it explicitly.
    private actor Reader: BrailleRecognizer {
        var calls: [PageSideMode] = []
        var orientations: [PageOrientation] = []
        var waiting = false
        var selections: [PageCornerSelection] = []
        var detections = 0
        let initialCorners: PageCorners?
        let holdFirstDetection: Bool
        private var pendingDetection: CheckedContinuation<PageCorners?, Never>?

        init(initialCorners: PageCorners? = nil, holdFirstDetection: Bool = false) {
            self.initialCorners = initialCorners
            self.holdFirstDetection = holdFirstDetection
        }

        func detectCorners(in image: CGImage) async -> PageCorners? {
            detections += 1
            if holdFirstDetection && detections == 1 {
                return await withCheckedContinuation { pendingDetection = $0 }
            }
            return initialCorners
        }

        func releaseDetection(_ corners: PageCorners?) {
            pendingDetection?.resume(returning: corners)
            pendingDetection = nil
        }
        private var continuation: CheckedContinuation<BrailleResult, Error>?
        private var report: (@Sendable (Double) -> Void)?

        func recognize(image: CGImage, mode: PageSideMode, selection: PageCornerSelection,
                       orientation: PageOrientation,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> BrailleResult {
            calls.append(mode)
            orientations.append(orientation)
            selections.append(selection)
            report = progress
            return try await withCheckedThrowingContinuation {
                continuation = $0
                waiting = true
            }
        }

        func finish(_ outcome: Result<BrailleResult, Error>) {
            continuation?.resume(with: outcome)
            continuation = nil
            waiting = false
        }

        func emit(_ fraction: Double) { report?(fraction) }
    }

    private func page() throws -> CGImage {
        let context = CGContext(data: nil, width: 8, height: 9, bitsPerComponent: 8,
                                bytesPerRow: 8, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        return try XCTUnwrap(context?.makeImage())
    }

    @MainActor
    private func eventually(_ condition: () async -> Bool, file: StaticString = #filePath, line: UInt = #line)
        async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !(await condition()) {
            guard ContinuousClock.now < deadline else {
                XCTFail("Expected session transition timed out", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor
    func testCancelAndImmediateRetryDiscardLateResultAndSerializeNativeWork() async throws {
        let reader = Reader(initialCorners: .fullImage)
        let session = ScanSession(recognizer: reader)
        let input = try page()
        session.review(input)
        try await eventually { !session.isDetectingCorners }
        XCTAssertEqual(session.pageCorners, .fullImage)
        let edited = try XCTUnwrap(PageCorners([CGPoint(x: 0.1, y: 0.1), CGPoint(x: 1, y: 0),
                                                CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]))
        session.applyCorners(edited)
        session.side = .double
        session.recognize()
        try await eventually { await reader.waiting }
        session.cancel()
        guard case .review(let kept) = session.stage else { return XCTFail("Cancelled job must restore review") }
        XCTAssertTrue(input === kept)
        XCTAssertEqual(session.pageCorners, edited)

        session.side = .single
        session.recognize()
        // A camera callback or second user tap cannot replace the pending recognition.
        session.review(try page())
        session.recognize()
        let stale = BrailleResult(text: "stale", width: 8, height: 9)
        await reader.finish(.success(stale))
        try await eventually { await reader.calls.count == 2 }
        let modes = await reader.calls
        XCTAssertEqual(modes, [.double, .single])
        let selections = await reader.selections
        XCTAssertEqual(selections, [.reviewed(edited), .reviewed(edited)])
        let detections = await reader.detections
        XCTAssertEqual(detections, 1)
        guard case .processing = session.stage else { return XCTFail("Late result replaced new job") }
        await reader.emit(0.6)
        await reader.emit(0.1)
        try await eventually {
            if case .processing(_, let progress) = session.stage { return progress == 0.6 }
            return false
        }
        let raw = BrailleResult(text: "⠁ ⠃\n⠉", width: 8, height: 9)
        await reader.finish(.success(raw))
        try await eventually {
            if case let .result(_, output, _) = session.stage { return output.text == raw.text }
            return false
        }
        session.retake()
        XCTAssertNil(session.pageCorners)
        guard case .input = session.stage else { return XCTFail("Retake must return to scanner") }
    }

    @MainActor
    func testImportAndRecognitionErrorsOfferRecoveryWithTheOriginalImage() async throws {
        let reader = Reader()
        let session = ScanSession(recognizer: reader)
        session.importPhoto { throw CocoaError(.fileReadCorruptFile) }
        try await eventually {
            if case .importError = session.stage { return true }
            return false
        }
        let input = try page()
        session.importPhoto { input }
        try await eventually {
            if case .review = session.stage { return true }
            return false
        }
        session.recognize()
        try await eventually { await reader.waiting }
        await reader.finish(.failure(CocoaError(.fileNoSuchFile)))
        try await eventually {
            if case let .recognitionError(image, message) = session.stage {
                return image === input && !message.isEmpty
            }
            return false
        }
        session.applyCorners(.fullImage)
        session.resetCorners()
        XCTAssertNil(session.pageCorners)
        session.recognize()
        try await eventually { await reader.calls.count == 2 }
        let selections = await reader.selections
        XCTAssertEqual(selections, [.reviewed(nil), .reviewed(nil)])
        await reader.finish(.success(BrailleResult(text: "", width: 8, height: 9)))
        try await eventually {
            if case let .result(_, output, _) = session.stage { return output.text.isEmpty }
            return false
        }
    }

    @MainActor
    func testLateDetectionCannotReplaceCornersOfNextReview() async throws {
        let reader = Reader(holdFirstDetection: true)
        let session = ScanSession(recognizer: reader)
        session.review(try page())
        try await eventually { await reader.detections == 1 }
        session.retake()
        session.review(try page())
        try await eventually { !session.isDetectingCorners }
        await reader.releaseDetection(.fullImage)
        session.recognize()
        try await eventually { await reader.waiting }
        let selections = await reader.selections
        XCTAssertEqual(selections, [.reviewed(nil)])
        await reader.finish(.success(BrailleResult(text: "", width: 8, height: 9)))
    }

    @MainActor
    func testSignImportBypassesPageDetectionAndUsesOnlySignReader() async throws {
        let document = Reader(initialCorners: .fullImage)
        let sign = Reader(initialCorners: .fullImage)
        let session = ScanSession(recognizer: document, signRecognizer: sign, defaultSide: .double)
        let image = try page()
        session.selectSubject(.sign)
        session.importPhoto { image }
        try await eventually { if case .review = session.stage { return true }; return false }
        session.selectSubject(.document)
        session.applyCorners(.fullImage)
        XCTAssertEqual(session.subject, .sign)
        XCTAssertNil(session.pageCorners)
        XCTAssertFalse(session.isDetectingCorners)
        session.recognize()
        try await eventually { await sign.waiting }
        let signModes = await sign.calls
        let paperCalls = await document.calls
        let signDetections = await sign.detections
        let paperDetections = await document.detections
        let orientations = await sign.orientations
        XCTAssertEqual(orientations, [.original])
        XCTAssertEqual(signModes, [.unknown])
        XCTAssertTrue(paperCalls.isEmpty)
        XCTAssertEqual(signDetections + paperDetections, 0)
        await sign.finish(.success(BrailleResult(text: "⠁", width: 8, height: 9)))
        try await eventually { if case .result = session.stage { return true }; return false }
        session.retake()
        XCTAssertEqual(session.subject, .sign)
        session.selectSubject(.document)
        session.review(image)
        try await eventually { session.pageCorners == .fullImage }
    }

    @MainActor
    func testSamePhotoRetryKeepsCropAndForcesChosenOrientationUntilRetake() async throws {
        let reader = Reader()
        let session = ScanSession(recognizer: reader)
        let input = try page()
        session.review(input)
        try await eventually { !session.isDetectingCorners }
        session.applyCorners(.fullImage)
        session.side = .single
        session.recognize()
        try await eventually { await reader.waiting }
        await reader.finish(.success(BrailleResult(text: "", width: 8, height: 9)))
        try await eventually { if case .result = session.stage { return true }; return false }
        session.reviewAgain()
        guard case let .review(kept) = session.stage else { return XCTFail("Missing review") }
        XCTAssertTrue(input === kept)
        XCTAssertEqual(session.pageCorners, .fullImage)
        XCTAssertEqual(session.side, .single)
        session.orientation = .right
        session.recognize()
        try await eventually { await reader.waiting }
        let directions = await reader.orientations
        let detections = await reader.detections
        XCTAssertEqual(directions, [.automatic, .right])
        XCTAssertEqual(detections, 1)
        await reader.finish(.success(BrailleResult(text: "⠁", width: 8, height: 9, quarterTurns: 1)))
        try await eventually { if case .result = session.stage { return true }; return false }
        session.retake()
        XCTAssertEqual(session.orientation, .automatic)
        XCTAssertNil(session.pageCorners)
    }

    func testOrientationRoundTripPreservesAllFourHandles() throws {
        let corners = try XCTUnwrap(PageCorners([CGPoint(x: 0.125, y: 0.25), CGPoint(x: 0.875, y: 0.125),
                                                CGPoint(x: 1, y: 0.75), CGPoint(x: 0, y: 1)]))
        let image = try page()
        for direction in PageOrientation.allCases {
            let displayed = direction.transform(corners)
            XCTAssertEqual(direction.transform(displayed, inverse: true), corners)
            XCTAssertEqual(direction.transform(.fullImage), .fullImage)
            XCTAssertNil(direction.transform(nil))
        }
        XCTAssertEqual(PageOrientation.right.transform(corners)?.points.first, CGPoint.zero)
        XCTAssertEqual(PageOrientation.right.displaySize(image), CGSize(width: 9, height: 8))
        XCTAssertEqual(PageOrientation.halfTurn.displaySize(image), CGSize(width: 8, height: 9))
    }

    @MainActor
    func testDefaultPageSideAppliesToNewScansAndResetsAfterRetake() async throws {
        let reader = Reader()
        let session = ScanSession(recognizer: reader, defaultSide: .single)
        XCTAssertEqual(session.side, .single)

        session.applyDefaultSide(.double)
        XCTAssertEqual(session.side, .double)

        session.review(try page())
        // Per-scan override does not get clobbered while reviewing.
        session.side = .single
        session.applyDefaultSide(.unknown)
        XCTAssertEqual(session.side, .single)

        session.retake()
        XCTAssertEqual(session.side, .unknown)
    }
}
