import CoreGraphics
import CoreML
import NaturalSceneCore
import XCTest
@testable import Debrailler

final class NaturalSceneImageTests: XCTestCase {
    private func image() throws -> CGImage {
        let bytes = (0..<36).map { UInt8($0 * 7) }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        return try XCTUnwrap(CGImage(width: 4, height: 3, bitsPerComponent: 8, bitsPerPixel: 24,
                                     bytesPerRow: 12, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false,
                                     intent: .defaultIntent))
    }

    private func rgb(_ a: MLMultiArray, atX x: Int, y: Int) -> [Int] {
        (0..<3).map { c in
            Int((a[[0, NSNumber(value: c), NSNumber(value: y), NSNumber(value: x)]].floatValue * 255).rounded())
        }
    }

    // Golden pixels from the Python OpenCV uint8 preprocessing, before NCHW conversion.
    func testStage1AreaLinearAndLetterbox() throws {
        let raster = try NaturalSceneImage(image())
        let small = SceneCanvas.region(width: 4, height: 3, size: 2)
        let reduced = try raster.tensor(crop: raster.bounds, canvas: small, view: .orig, arm: nil)
        XCTAssertEqual(rgb(reduced, atX: 0, y: 0), [38, 46, 52])
        XCTAssertEqual(rgb(reduced, atX: 1, y: 1), [192, 200, 206])
        let crop = SceneCrop(x0: 1, y0: 1, x1: 4, y1: 3)
        let canvas = SceneCanvas.region(width: 3, height: 2, size: 6)
        let input = try raster.tensor(crop: crop, canvas: canvas, view: .orig, arm: nil)
        XCTAssertEqual(input.shape, [1, 3, 6, 6])
        XCTAssertEqual(rgb(input, atX: 0, y: 0), [114, 114, 114])
        XCTAssertEqual(rgb(input, atX: 0, y: canvas.padY), [105, 112, 119])
        XCTAssertEqual(rgb(input, atX: 3, y: canvas.padY + 2), [194, 201, 208])
    }

    func testCubicFlipsPrecedeConstantAndReplicateBorders() throws {
        let raster = try NaturalSceneImage(image())
        let crop = SceneCrop(x0: 1, y0: 1, x1: 4, y1: 3)
        let fact = SceneCanvas.window(width: 3, height: 2, arm: .factorized)
        let x = try raster.tensor(crop: crop, canvas: fact, view: .hflip, arm: .factorized)
        XCTAssertEqual(rgb(x, atX: fact.padX - 1, y: fact.padY), [114, 114, 114])
        XCTAssertEqual(rgb(x, atX: fact.padX, y: fact.padY), [140, 147, 154])
        XCTAssertEqual(rgb(x, atX: fact.padX + 9, y: fact.padY + 6), [173, 180, 187])
        let hybrid = SceneCanvas.window(width: 3, height: 2, arm: .hybrid)
        let y = try raster.tensor(crop: crop, canvas: hybrid, view: .vflip, arm: .hybrid)
        XCTAssertEqual(rgb(y, atX: 0, y: 0), [196, 203, 210])
        XCTAssertEqual(rgb(y, atX: hybrid.width - 1, y: hybrid.height - 1), [140, 147, 154])
    }

    func testCoreMLOutputAdapterHandlesNoncontiguousDenseMaps() throws {
        let buffer = UnsafeMutablePointer<Float>.allocate(capacity: 80)
        buffer.initialize(repeating: -1, count: 80)
        let a = try MLMultiArray(dataPointer: buffer, shape: [1, 2, 2, 3], dataType: .float32,
                                 strides: [80, 40, 10, 2], deallocator: { p in
            p.assumingMemoryBound(to: Float.self).deallocate()
        })
        for c in 0..<2 {
            for y in 0..<2 {
                for x in 0..<3 { buffer[c * 40 + y * 10 + x * 2] = Float(c * 6 + y * 3 + x) }
            }
        }
        let unpacked = try CoreMLNaturalSceneRecognizer.unpack(a, shape: [1, 2, 2, 3])
        XCTAssertEqual(unpacked.channels, 2)
        XCTAssertEqual(unpacked.anchors, 6)
        XCTAssertEqual(unpacked.values, (0..<12).map(Float.init))
        XCTAssertThrowsError(try CoreMLNaturalSceneRecognizer.unpack(a, shape: [1, 2, 6]))
    }

    func testMissingModelsAllowCornerFreeReviewAndReportReadError() async throws {
        let recognizer = CoreMLNaturalSceneRecognizer(modelDirectory: nil)
        let photo = try image()
        let corners = await recognizer.detectCorners(in: photo)
        XCTAssertNil(corners)
        do {
            _ = try await recognizer.recognize(image: photo, mode: .unknown) { _ in }
            XCTFail("Expected a missing-model error")
        } catch RecognitionError.modelUnavailable { }
    }
}
