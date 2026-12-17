import CBraille
import CoreGraphics
import CoreML
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Debrailler

final class RecognitionTests: XCTestCase {
    /// RGB rows in reading order. Alpha is deliberately absent in the source fixture.
    private func image(_ rgb: [UInt8], width: Int, height: Int) throws -> CGImage {
        let provider = try XCTUnwrap(CGDataProvider(data: Data(rgb) as CFData))
        return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24,
                                     bytesPerRow: 3 * width, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false,
                                     intent: .defaultIntent))
    }

    func testOrientationPreservesUprightRGBPixels() throws {
        let rgba: [[UInt8]] = [
            [255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255],
            [255, 255, 255, 255], [0, 0, 0, 255], [128, 128, 128, 255]
        ]
        let source = try image(rgba.flatMap { $0.prefix(3) }, width: 3, height: 2)
        XCTAssertEqual(try InputAdapter.rgba(source, width: 3, height: 2), rgba.flatMap { $0 })
        for (orientation, order) in [(6, [3, 0, 4, 1, 5, 2]), (5, [0, 3, 1, 4, 2, 5])] {
            let encoded = NSMutableData()
            let target = try XCTUnwrap(CGImageDestinationCreateWithData(encoded, UTType.tiff.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(target, source, [kCGImagePropertyOrientation: orientation] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(target))
            let decoded = try InputAdapter.orientedImage(from: encoded as Data)
            XCTAssertEqual(decoded.width, 2)
            XCTAssertEqual(decoded.height, 3)
            XCTAssertEqual(try InputAdapter.rgba(decoded, width: 2, height: 3), order.flatMap { rgba[$0] })
        }
        XCTAssertThrowsError(try InputAdapter.orientedImage(from: Data()))
    }

    func testOriginalImageLimitsBeforeAllocation() {
        XCTAssertNoThrow(try InputAdapter.validate(width: 16_384, height: 1))
        XCTAssertThrowsError(try InputAdapter.validate(width: 16_385, height: 1))
        XCTAssertThrowsError(try InputAdapter.validate(width: 1, height: Int.max))
        XCTAssertThrowsError(try InputAdapter.validate(width: -1, height: 1))
        XCTAssertNoThrow(try InputAdapter.validate(width: 8064, height: 6048))
        XCTAssertNoThrow(try InputAdapter.validate(width: 6048, height: 8064))
        XCTAssertNoThrow(try InputAdapter.validate(width: 8000, height: 6500))
        XCTAssertThrowsError(try InputAdapter.validate(width: 8000, height: 6501)) { error in
            guard case RecognitionError.imageTooLarge = error else {
                return XCTFail("Expected imageTooLarge, got \(error)")
            }
        }
        XCTAssertThrowsError(try InputAdapter.validate(width: 16_384, height: 16_384))
    }

    func testCoreMLAdapterMapsPackedRGBToThreeNormalizedPlanes() throws {
        var rgb = [UInt8](repeating: 0, count: 1024 * 1024 * 3)
        rgb[0] = 255
        rgb[1] = 128
        rgb[rgb.count - 1] = 255
        let tile = try MLMultiArray(shape: [1, 3, 1024, 1024], dataType: .float32)
        rgb.withUnsafeBufferPointer { CoreMLTileProvider.fill(tile, rgb: $0.baseAddress!) }
        XCTAssertEqual(tile[[0, 0, 0, 0]].floatValue, 1)
        XCTAssertEqual(tile[[0, 1, 0, 0]].floatValue, 128 / Float(255), accuracy: 1e-6)
        XCTAssertEqual(tile[[0, 2, 1023, 1023]].floatValue, 1)
    }

    func testCoreMLOutputPlaneOrderAndContract() throws {
        let tile = try MLMultiArray(shape: [1, 9, 256, 256], dataType: .float32)
        for head in 0..<9 {
            tile[[0, NSNumber(value: head), 17, 31]] = NSNumber(value: Float(head) / 9)
        }
        var maps = [Float](repeating: 0, count: 9 * 256 * 256)
        try maps.withUnsafeMutableBufferPointer { try CoreMLTileProvider.copy(tile, to: $0.baseAddress!) }
        for head in 0..<9 {
            XCTAssertEqual(maps[(head * 256 + 17) * 256 + 31], Float(head) / 9)
        }
        let invalid = try MLMultiArray(shape: [1], dataType: .float32)
        XCTAssertThrowsError(try maps.withUnsafeMutableBufferPointer {
            try CoreMLTileProvider.copy(invalid, to: $0.baseAddress!)
        })
    }

    func testCoreMLStridedOutputIncludesLastPixelOfEveryHead() throws {
        let edge = CoreMLTileProvider.mapSize, heads = CoreMLTileProvider.heads
        let row = 2 * edge + 4, plane = row * edge, capacity = plane * heads
        let buffer = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
        buffer.initialize(repeating: -1, count: capacity)
        let tile = try MLMultiArray(dataPointer: buffer, shape: CoreMLTileProvider.outputShape,
                                    dataType: .float32, strides: [capacity, plane, row, 2].map(NSNumber.init(value:)),
                                    deallocator: { $0.assumingMemoryBound(to: Float.self).deallocate() })
        for head in 0..<heads {
            buffer[head * plane + (edge - 1) * row + (edge - 1) * 2] = Float(head)
        }
        var maps = [Float](repeating: 0, count: heads * edge * edge)
        try maps.withUnsafeMutableBufferPointer { try CoreMLTileProvider.copy(tile, to: $0.baseAddress!) }
        for head in 0..<heads {
            XCTAssertEqual(maps[(head + 1) * edge * edge - 1], Float(head))
        }
    }

    func testGeometryFromRectifiedResultMapsBackToOriginal() throws {
        let result = BrailleResult(text: "⠁ ⠃\n⠉", width: 20, height: 10,
                                   dots: [BrailleDot(xy: [9.5, 4.5], side: "recto")],
                                   quarterTurns: 2, orientationRetried: true)
        let quad = [CGPoint(x: 10, y: 90), CGPoint(x: 50, y: 90), CGPoint(x: 50, y: 70), CGPoint(x: 10, y: 70)]
        let original = try result.inOriginalImage(width: 120, height: 100, corners: quad)
        XCTAssertEqual(original.dots[0].xy, [29.5, 19.5])
        XCTAssertEqual(original.text, result.text)
        XCTAssertEqual(original.quarterTurns, 2)
        XCTAssertTrue(original.orientationRetried)
        XCTAssertEqual(original.width, 120)
        XCTAssertEqual(original.height, 100)
    }

    func testSwiftConsumesRealRustDecoderEmptyMap() throws {
        let maps = [Float](repeating: 0, count: 9 * 16 * 12)
        let result = try maps.withUnsafeBufferPointer { buffer in
            try BrailleResult(decoding: db_decode_hybrid(buffer.baseAddress, buffer.count, 64, 48, 128, 96, 12))
        }
        XCTAssertEqual(result.text, "")
        XCTAssertTrue(result.cells.isEmpty)
        XCTAssertEqual(result.width, 128)
        XCTAssertEqual(result.height, 96)
    }
}
