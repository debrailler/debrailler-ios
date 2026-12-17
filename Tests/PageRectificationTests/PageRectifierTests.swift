import CoreImage
import XCTest
@testable import PageRectification

final class PageRectifierTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 160, height: 220)

    func testBlankFallbackIsUprightAndUsesFullSearch() throws {
        let context = CIContext()
        let blank = CIImage(color: .white).cropped(to: bounds)
        let original = try XCTUnwrap(context.createCGImage(blank, from: bounds))
        let view = try PageRectifier(context: context).prepare(original, orientation: .right)
        XCTAssertFalse(view.rectified)
        XCTAssertNil(view.candidateDotPitches)
        XCTAssertEqual(view.image.width, 220)
        XCTAssertEqual(view.image.height, 160)
    }

    func testCorrectionPreservesReadingOrientationAndUsesRectifiedWidth() throws {
        let context = CIContext()
        let brightTop = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 110, width: 160, height: 110))
        let image = brightTop.composited(over: CIImage(color: .black).cropped(to: bounds))
        let corners = [CGPoint(x: 29, y: 198), CGPoint(x: 135, y: 190),
                       CGPoint(x: 146, y: 20), CGPoint(x: 12, y: 29)]
        let rectifier = PageRectifier(context: context)
        let selection = try XCTUnwrap(PageCorners(corners.map {
            CGPoint(x: $0.x / bounds.width, y: 1 - $0.y / bounds.height)
        }))
        let source = try XCTUnwrap(context.createCGImage(image, from: bounds))
        let view = try rectifier.prepare(source, orientation: .up, selection: .reviewed(selection))
        let result = view.image
        let sourceCorners = try XCTUnwrap(view.sourceCorners)
        for (actual, expected) in zip(sourceCorners, corners) {
            XCTAssertEqual(actual.x, expected.x, accuracy: 0.00001)
            XCTAssertEqual(actual.y, expected.y, accuracy: 0.00001)
        }
        XCTAssertEqual(result.width, 121)
        XCTAssertEqual(view.candidateDotPitches, [0.85, 1, 1.15].map { $0 * (121.0 / 98) })
        let corrected = CIImage(cgImage: result)
        func brightness(_ fraction: CGFloat) -> UInt8 {
            var rgba = Array(repeating: UInt8(0), count: 4)
            let area = CGRect(x: (corrected.extent.width / 2).rounded(),
                              y: (fraction * corrected.extent.height).rounded(), width: 1, height: 1)
            rgba.withUnsafeMutableBytes {
                context.render(corrected, toBitmap: $0.baseAddress!, rowBytes: 4, bounds: area,
                               format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            }
            return rgba[0]
        }
        XCTAssertGreaterThan(brightness(0.8), 230)
        XCTAssertLessThan(brightness(0.2), 25)
        var clipped = corners
        clipped[0].x = 0
        XCTAssertFalse(rectifier.plausibleDetection(clipped, in: bounds))
        let atEdge = try XCTUnwrap(PageCorners(clipped.map {
            CGPoint(x: $0.x / bounds.width, y: 1 - $0.y / bounds.height)
        }))
        let crop = try rectifier.prepare(source, orientation: .up, selection: .reviewed(atEdge))
        XCTAssertTrue(crop.rectified)
        XCTAssertNil(crop.candidateDotPitches)
    }

    func testReviewedFullImageAndMissingDetectionKeepAllOriginalPixels() throws {
        let context = CIContext()
        let source = try XCTUnwrap(context.createCGImage(CIImage(color: .white).cropped(to: bounds), from: bounds))
        let rectifier = PageRectifier(context: context)
        for corners: PageCorners? in [nil, .fullImage] {
            let result = try rectifier.prepare(source, orientation: .up, selection: .reviewed(corners))
            XCTAssertTrue(result.image === source)
            XCTAssertNil(result.sourceCorners)
        }
    }

    func testObliqueEditsStayWithinSourcePixelCountAndDimension() throws {
        let context = CIContext()
        let rectifier = PageRectifier(context: context)
        let panorama = CGRect(x: 0, y: 0, width: 640, height: 64)
        let diamond = [CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 0.5), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 0.5)]
        let square = CGRect(x: 0, y: 0, width: 100, height: 100)
        let diagonal = [CGPoint(x: 0.1, y: 0), CGPoint(x: 1, y: 0.9), CGPoint(x: 0.9, y: 1), CGPoint(x: 0, y: 0.1)]
        for (bounds, points) in [(panorama, diamond), (square, diagonal)] {
            let source = try XCTUnwrap(context.createCGImage(CIImage(color: .white).cropped(to: bounds), from: bounds))
            let corners = try XCTUnwrap(PageCorners(points))
            let result = try rectifier.prepare(source, orientation: .up, selection: .reviewed(corners))
            XCTAssertTrue(result.rectified)
            XCTAssertLessThanOrEqual(result.image.width * result.image.height, source.width * source.height)
            XCTAssertLessThanOrEqual(max(result.image.width, result.image.height), max(source.width, source.height))
        }
    }

    func testCornerValidationRejectsCrossedCollapsedAndOffImageEdits() {
        let points = PageCorners.fullImage.points
        XCTAssertNil(PageCorners([points[0], points[2], points[1], points[3]]))
        XCTAssertNil(PageCorners([points[0], points[1], points[1], points[3]]))
        XCTAssertNil(PageCorners([points[0], points[1], CGPoint(x: -0.1, y: 1), points[3]]))
        let small = [points[0], CGPoint(x: 0.01, y: 0), CGPoint(x: 0.01, y: 0.01), CGPoint(x: 0, y: 0.01)]
        XCTAssertNil(PageCorners(small, imageSize: bounds.size))
        XCTAssertNotNil(PageCorners(small, imageSize: CGSize(width: 4000, height: 3000)))
        XCTAssertNil(PageCorners([points[0], points[1], CGPoint(x: CGFloat.nan, y: 1), points[3]]))
    }
}
